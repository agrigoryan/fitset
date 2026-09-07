#include "view.h"
#include "rlgl.h"

#include <stdio.h>
#include <string.h>

int main(int argc, char **argv) {
    const char *screenshot = NULL;
    if (argc == 3 && strcmp(argv[1], "--smoke") == 0)
        screenshot = argv[2];
    else if (argc != 1) {
        fprintf(stderr, "Usage: fitset-spectrum [--smoke screenshot.png]\n");
        return argc == 2 && strcmp(argv[1], "--help") == 0 ? 0 : 1;
    }
    App app = {.selected = -1, .speed = 1};
    puzzle_init(&app.puzzle);
    if (!puzzle_build(&app.puzzle, 0, 3)) {
        fprintf(stderr, "%s\n", app.puzzle.error);
        puzzle_destroy(&app.puzzle);
        return 1;
    }
    SetConfigFlags(FLAG_WINDOW_RESIZABLE | FLAG_VSYNC_HINT | FLAG_WINDOW_HIGHDPI);
    InitWindow(VIEW_WIDTH, VIEW_HEIGHT, "Spectrum | Fitset + raylib");
    if (!IsWindowReady()) {
        puzzle_destroy(&app.puzzle);
        return 1;
    }
    SetWindowMinSize(960, 656);
    SetTargetFPS(60);
    if (screenshot) {
        app.running = true;
        app.selected = 17;
    }
    int frames = 0, result = 0;
    const uint64_t quanta[] = {32, 512, 8192};
    while (!WindowShouldClose()) {
        if (screenshot && frames == 30)
            SetWindowSize(960, 656);
        if (screenshot && frames == 60)
            SetWindowSize(VIEW_WIDTH, VIEW_HEIGHT);
        float sx = (float)GetScreenWidth() / VIEW_WIDTH;
        float sy = (float)GetScreenHeight() / VIEW_HEIGHT;
        float scale = sx < sy ? sx : sy;
        Vector2 offset = {(GetScreenWidth() - VIEW_WIDTH * scale) / 2,
            (GetScreenHeight() - VIEW_HEIGHT * scale) / 2};
        Vector2 mouse = GetMousePosition();
        app.mouse = (Vector2){(mouse.x - offset.x) / scale, (mouse.y - offset.y) / scale};
        if (!screenshot)
            view_update(&app);
        if (app.running) {
            if (!puzzle_step(&app.puzzle, quanta[app.speed]) ||
                app.puzzle.metrics.state != FITSET_RUNNING)
                app.running = false;
            view_sample(&app);
        }
        if (app.puzzle.error[0]) {
            fprintf(stderr, "%s\n", app.puzzle.error);
            result = 1;
            break;
        }
        BeginDrawing();
        ClearBackground((Color){12, 21, 31, 255});
        // Preserve raylib's framebuffer DPI transform while fitting logical UI coordinates.
        rlPushMatrix();
        rlTranslatef(offset.x, offset.y, 0);
        rlScalef(scale, scale, 1);
        view_draw(&app);
        rlPopMatrix();
        EndDrawing();
        frames++;
        if (screenshot && ((frames >= 120 && !app.running) || frames == 1200)) {
            Image image = LoadImageFromScreen();
            bool saved = ExportImage(image, screenshot);
            UnloadImage(image);
            result = puzzle_valid(&app.puzzle) && saved ? 0 : 1;
            printf("Spectrum native render and assignment: %s\n", result ? "FAIL" : "PASS");
            break;
        }
    }
    if (screenshot && frames < 120)
        result = 1;
    puzzle_destroy(&app.puzzle);
    CloseWindow();
    return result;
}
