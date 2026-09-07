#ifndef SPECTRUM_VIEW_H
#define SPECTRUM_VIEW_H

#include "puzzle.h"
#include "raylib.h"

enum { VIEW_WIDTH = 1200, VIEW_HEIGHT = 820, HISTORY_SIZE = 160 };

typedef struct App {
    Puzzle puzzle;
    bool running;
    int selected;
    uint32_t speed;
    float history[HISTORY_SIZE];
    uint32_t history_count;
    Vector2 mouse;
} App;

void view_update(App *app);
void view_draw(const App *app);
void view_sample(App *app);

#endif
