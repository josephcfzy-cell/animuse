#ifndef ANIMUSE_LUA_H
#define ANIMUSE_LUA_H

#include <stdint.h>
#include <stddef.h>

// Narrow public ABI. Swift never holds a lua_State, runs Lua callbacks, or
// receives a longjmp. Target IDs are 1-based handles local to one preview.
typedef struct AMLScene AMLScene;
typedef double (*AMLSample)(void *context, int32_t target, int32_t channel, int32_t frame, int32_t query);
typedef struct {
    int32_t operation, target, channel, frame;
    double value, x1, y1, x2, y2;
    char text[193];
} AMLEdit;

AMLScene *aml_create(void);
void aml_dispose(AMLScene *scene);
int32_t aml_push_target(AMLScene *scene, int32_t kind, const char *name,
                        int32_t writable, int32_t topLevel, int32_t visible,
                        int32_t choices, int32_t flags);
int32_t aml_run_clock(AMLScene *scene, const char *source, size_t length, int32_t nominal,
                      int32_t denominator, int32_t last, int32_t current, void *context, AMLSample sample);
int32_t aml_run(AMLScene *scene, const char *source, size_t length, int32_t fps,
                int32_t last, int32_t current, void *context, AMLSample sample);
const AMLEdit *aml_edit(const AMLScene *scene, int32_t index);
const char *aml_text(const AMLEdit *edit);
const char *aml_error(const AMLScene *scene);
const char *aml_version(void);
const char *aml_license(void);

#endif
