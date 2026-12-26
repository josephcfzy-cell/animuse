// Linux live previews use the same librsvg / Cairo adapter as FrameRender.
// Read one self-contained Animuse SVG with no base URL. Stream the PNG
// directly to the SSH client. No preview files are created or overwritten.
#include "../Tools/FrameRender/C/SVGHost.h"
#include <stdio.h>
#include <stdlib.h>

extern int cairo_surface_write_to_png_stream(void *surface,
    int (*write_chunk)(void *, const uint8_t *, unsigned int), void *closure);

static int write_png(void *output, const uint8_t *bytes, unsigned int count) {
    return fwrite(bytes, 1, count, output) == count ? 0 : 11; // CAIRO_STATUS_WRITE_ERROR
}

int main(void) {
    enum { width = 1920, height = 1080, stride = width * 4, limit = 12 * 1024 * 1024 };
    FrameViewport box = {0, 0, width, height};
    uint8_t *svg = malloc(limit + 1);
    if (!svg) return 1;
    size_t length = fread(svg, 1, limit + 1, stdin);
    void *document = length && length <= limit && !ferror(stdin)
        ? rsvg_handle_new_from_data(svg, length, NULL) : NULL;
    free(svg);
    if (!document) return 2;
    uint8_t *pixels = calloc(height, stride);
    void *surface = pixels ? cairo_image_surface_create_for_data(pixels, 0, width, height, stride) : NULL;
    void *context = surface && !cairo_surface_status(surface) ? cairo_create(surface) : NULL;
    int ok = context && rsvg_handle_render_document(document, context, &box, NULL)
        && !cairo_status(context) && !cairo_surface_write_to_png_stream(surface, write_png, stdout)
        && !fflush(stdout);
    if (context) cairo_destroy(context);
    if (surface) cairo_surface_destroy(surface);
    free(pixels);
    g_object_unref(document);
    return ok ? 0 : 3;
}
