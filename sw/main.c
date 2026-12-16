#include <stdio.h>
#include <stdint.h>
#include <unistd.h>
#include "system.h"
#include "altera_avalon_pio_regs.h"
#include "altera_avalon_jtag_uart_regs.h"

// Grid dimensions (28x24 total, 26x22 playable interior inside walls)
#define GRID_W  28
#define GRID_H  24
#define MAX_LEN (26 * 22)

// Tile codes written to Tile Map BRAM
#define TILE_EMPTY 0
#define TILE_WALL  1
#define TILE_SNAKE 2
#define TILE_FOOD  3

// Game FSM states (game_state[1:0])
#define STATE_IDLE      0
#define STATE_PLAY      1
#define STATE_GAME_OVER 2

// Direction commands (direction_cmd[2:0])
#define DIR_NONE  0
#define DIR_UP    1
#define DIR_DOWN  2
#define DIR_LEFT  3
#define DIR_RIGHT 4

// AD7843 touch calibration for TRDB-LTM (X/Y swapped and inverted)
#define RX_HIGH  3780
#define RX_LOW   300
#define RY_LEFT  4000
#define RY_RIGHT 170

typedef struct {
    uint8_t x;
    uint8_t y;
} Point;

static uint8_t  grid[GRID_H][GRID_W];
static Point    body[MAX_LEN];
static uint16_t head_idx = 0;
static uint16_t tail_idx = 0;

static uint8_t  game_state  = STATE_IDLE;
static uint8_t  cur_dir     = DIR_RIGHT;
static uint8_t  pending_dir = DIR_NONE;
static Point    food_pos    = {18, 12};
static uint16_t score       = 0;
static uint8_t  prev_touch  = 0;

// Non-blocking JTAG UART print (never hangs if nios2-terminal is closed)
static void log_msg(const char *s) {
    while (*s) {
        if ((IORD_ALTERA_AVALON_JTAG_UART_CONTROL(JTAG_UART_BASE) >> 16) == 0) {
            return;
        }
        IOWR_ALTERA_AVALON_JTAG_UART_DATA(JTAG_UART_BASE, *s++);
    }
}

static void log_score(const char *prefix, uint16_t val) {
    char buf[32];
    snprintf(buf, sizeof(buf), "%s%u\n", prefix, val);
    log_msg(buf);
}

// Write one tile to dual-port BRAM via tile_ctrl PIO
static void write_tile(uint8_t x, uint8_t y, uint8_t code) {
    uint16_t addr = (uint16_t)y * GRID_W + x;
    uint32_t word = (((uint32_t)(code & 0x03)) << 10) | (addr & 0x3FF);

    IOWR_ALTERA_AVALON_PIO_DATA(TILE_CTRL_BASE, word | (1u << 12)); // write_enable = 1
    IOWR_ALTERA_AVALON_PIO_DATA(TILE_CTRL_BASE, word);               // write_enable = 0
}

// Update game_state PIO for LCD rendering
static void set_state(uint8_t st) {
    game_state = st;
    IOWR_ALTERA_AVALON_PIO_DATA(GAME_STATE_BASE, st & 0x03);
}

// Soft-Key Decoder: maps raw AD7843 ADC values to the 4 on-screen buttons
static uint8_t read_soft_key(void) {
    if ((IORD_ALTERA_AVALON_PIO_DATA(PEN_DOWN_BASE) & 0x01) == 0) {
        prev_touch = 0;
        IOWR_ALTERA_AVALON_PIO_DATA(ACTIVE_KEY_BASE, 0);
        return DIR_NONE;
    }

    int rx = IORD_ALTERA_AVALON_PIO_DATA(RAW_X_BASE) & 0xFFF;
    int ry = IORD_ALTERA_AVALON_PIO_DATA(RAW_Y_BASE) & 0xFFF;
    if (rx < 50 || ry < 50) return DIR_NONE;

    int px_x = (RY_LEFT - ry) * 800 / (RY_LEFT - RY_RIGHT);
    int px_y = (RX_HIGH - rx) * 480 / (RX_HIGH - RX_LOW);

    uint8_t key_mask = 0;
    uint8_t dir = DIR_NONE;
    if (px_x >= 630 && px_x < 730 && px_y >= 65  && px_y < 175) { key_mask = 1; dir = DIR_UP;    }
    if (px_x >= 630 && px_x < 730 && px_y >= 305 && px_y < 415) { key_mask = 2; dir = DIR_DOWN;  }
    if (px_x >= 555 && px_x < 650 && px_y >= 185 && px_y < 295) { key_mask = 4; dir = DIR_LEFT;  }
    if (px_x >= 710 && px_x < 805 && px_y >= 185 && px_y < 295) { key_mask = 8; dir = DIR_RIGHT; }

    IOWR_ALTERA_AVALON_PIO_DATA(ACTIVE_KEY_BASE, key_mask);

    // Rising-edge detection prevents duplicate commands while holding a button
    if (prev_touch == 0 && dir != DIR_NONE) {
        prev_touch = 1;
        return dir;
    }
    return DIR_NONE;
}

// Food Placement Manager: samples hardware LFSR with linear fallback
static void spawn_food(void) {
    for (int tries = 0; tries < 16; tries++) {
        uint16_t r = IORD_ALTERA_AVALON_PIO_DATA(RAND_VAL_BASE) & 0xFFFF;
        uint8_t fx = 1 + (r & 0xFF) % 26;
        uint8_t fy = 1 + ((r >> 8) & 0xFF) % 22;
        if (grid[fy][fx] == TILE_EMPTY) {
            food_pos.x = fx; food_pos.y = fy;
            grid[fy][fx] = TILE_FOOD;
            write_tile(fx, fy, TILE_FOOD);
            return;
        }
    }

    for (uint8_t y = 1; y <= 22; y++) {
        for (uint8_t x = 1; x <= 26; x++) {
            if (grid[y][x] == TILE_EMPTY) {
                food_pos.x = x; food_pos.y = y;
                grid[y][x] = TILE_FOOD;
                write_tile(x, y, TILE_FOOD);
                return;
            }
        }
    }
}

// Draw border walls, 3-segment snake, and initial food
static void init_game(void) {
    score = 0;
    cur_dir = DIR_RIGHT;
    pending_dir = DIR_NONE;

    for (uint8_t y = 0; y < GRID_H; y++) {
        for (uint8_t x = 0; x < GRID_W; x++) {
            uint8_t t = (x == 0 || x == GRID_W - 1 || y == 0 || y == GRID_H - 1)
                        ? TILE_WALL : TILE_EMPTY;
            grid[y][x] = t;
            write_tile(x, y, t);
        }
    }

    tail_idx = 0;
    head_idx = 2;
    for (uint8_t i = 0; i < 3; i++) {
        body[i].x = 12 + i;
        body[i].y = 12;
        grid[12][12 + i] = TILE_SNAKE;
        write_tile(12 + i, 12, TILE_SNAKE);
    }

    spawn_food();
}

static uint8_t is_opposite(uint8_t a, uint8_t b) {
    return (a == DIR_UP && b == DIR_DOWN)  || (a == DIR_DOWN && b == DIR_UP) ||
           (a == DIR_LEFT && b == DIR_RIGHT) || (a == DIR_RIGHT && b == DIR_LEFT);
}

// Snake Game Logic & FSM (IDLE -> PLAY -> GAME_OVER)
static void snake_step(uint8_t dir_cmd) {
    if (game_state == STATE_IDLE || game_state == STATE_GAME_OVER) {
        if (dir_cmd != DIR_NONE) {
            init_game();
            if (!is_opposite(cur_dir, dir_cmd)) {
                cur_dir = dir_cmd;
            }
            IOWR_ALTERA_AVALON_PIO_EDGE_CAP(GAME_TICK_BASE, 0x01);
            set_state(STATE_PLAY);
            log_msg("Game started!\n");
        }
        return;
    }

    // Latch turn while blocking immediate 180-degree reversal
    if (dir_cmd != DIR_NONE && !is_opposite(cur_dir, dir_cmd)) {
        pending_dir = dir_cmd;
    }

    // Wait for 5 Hz hardware game_tick pulse (PIO edge-capture flag)
    if ((IORD_ALTERA_AVALON_PIO_EDGE_CAP(GAME_TICK_BASE) & 0x01) == 0) {
        return;
    }
    IOWR_ALTERA_AVALON_PIO_EDGE_CAP(GAME_TICK_BASE, 0x01);

    if (pending_dir != DIR_NONE) {
        cur_dir = pending_dir;
        pending_dir = DIR_NONE;
    }

    Point next = body[head_idx];
    if      (cur_dir == DIR_UP)    next.y--;
    else if (cur_dir == DIR_DOWN)  next.y++;
    else if (cur_dir == DIR_LEFT)  next.x--;
    else if (cur_dir == DIR_RIGHT) next.x++;

    if (grid[next.y][next.x] == TILE_WALL) {
        set_state(STATE_GAME_OVER);
        log_score("GAME OVER! Score = ", score);
        return;
    }

    uint8_t ate = (next.x == food_pos.x && next.y == food_pos.y);
    if (ate) {
        score++;
    } else {
        // Remove tail before self-collision check so head can enter vacated cell
        Point tail = body[tail_idx];
        grid[tail.y][tail.x] = TILE_EMPTY;
        write_tile(tail.x, tail.y, TILE_EMPTY);
        tail_idx = (tail_idx + 1) % MAX_LEN;
    }

    if (grid[next.y][next.x] == TILE_SNAKE) {
        set_state(STATE_GAME_OVER);
        log_score("GAME OVER! Score = ", score);
        return;
    }

    head_idx = (head_idx + 1) % MAX_LEN;
    body[head_idx] = next;
    grid[next.y][next.x] = TILE_SNAKE;
    write_tile(next.x, next.y, TILE_SNAKE);

    if (ate) {
        spawn_food();
        log_score("Score: ", score);
    }
}

int main(void) {
    init_game();
    set_state(STATE_IDLE);
    IOWR_ALTERA_AVALON_PIO_EDGE_CAP(GAME_TICK_BASE, 0x01);
    log_msg("Snake ready! Tap any Soft-Key on LCD to start.\n");

    while (1) {
        uint8_t cmd = read_soft_key();
        snake_step(cmd);
        usleep(10000); // 10 ms polling period
    }
    return 0;
}
