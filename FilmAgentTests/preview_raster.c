// Linux live previews use the same librsvg / Cairo adapter as FrameRender.
// Read one self-contained Animuse SVG with no base URL. Stream the PNG
// directly to the SSH client. No preview files are created or overwritten.
#include "../Tools/FrameRender/C/SVGHost.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

extern int cairo_surface_write_to_png_stream(void *surface,
    int (*write_chunk)(void *, const uint8_t *, unsigned int), void *closure);

static int write_png(void *output, const uint8_t *bytes, unsigned int count) {
    return fwrite(bytes, 1, count, output) == count ? 0 : 11; // CAIRO_STATUS_WRITE_ERROR
}

// Live optical samples come from StandaloneSVG.rasterDocument with
// an integer gutter. Only recognize its exact centred full-HD viewBox.
// Never rescale a padded image into the picture area.
static int gutter(const uint8_t *data, size_t length) {
    char header[512];
    size_t count = length < sizeof(header) - 1 ? length : sizeof(header) - 1;
    memcpy(header, data, count);
    header[count] = '\0';
    const char *view = strstr(header, "viewBox=\"");
    double x, y, w, h;
    if (!view || sscanf(view, "viewBox=\"%lf %lf %lf %lf", &x, &y, &w, &h) != 4) return -1;
    if (x == 0 && y == 0 && w > 0 && h > 0) return 0; // existing unpadded previews
    if (!(x <= 0 && x >= -256 && x == y && (int)x == x &&
          w == 1920 - 2*x && h == 1080 - 2*y)) return -1;
    return (int)-x;
}

int main(void) {
    enum { width = 1920, height = 1080, limit = 12 * 1024 * 1024 };
    uint8_t *svg = malloc(limit + 1);
    if (!svg) return 1;
    size_t length = fread(svg, 1, limit + 1, stdin);
    int pad = gutter(svg, length);
    void *document = pad >= 0 && length && length <= limit && !ferror(stdin)
        ? rsvg_handle_new_from_data(svg, length, NULL) : NULL;
    free(svg);
    if (!document) return 2;
    int w = width + pad * 2, h = height + pad * 2, stride = w * 4;
    FrameViewport box = {0, 0, w, h};
    uint8_t *pixels = calloc(h, stride);
    void *surface = pixels ? cairo_image_surface_create_for_data(pixels, 0, w, h, stride) : NULL;
    void *context = surface && !cairo_surface_status(surface) ? cairo_create(surface) : NULL;
    int ok = context && !cairo_status(context)
        && rsvg_handle_render_document(document, context, &box, NULL) && !cairo_status(context);
    if (ok) {
        cairo_surface_flush(surface);
        uint8_t *origin = pixels + pad * stride + pad * 4;
        void *frame = cairo_image_surface_create_for_data(origin, 0, width, height, stride);
        ok = !cairo_surface_status(surface) && frame && !cairo_surface_status(frame)
            && !cairo_surface_write_to_png_stream(frame, write_png, stdout) && !fflush(stdout);
        if (frame) cairo_surface_destroy(frame);
    }
    if (context) cairo_destroy(context);
    if (surface) cairo_surface_destroy(surface);
    free(pixels);
    g_object_unref(document);
    return ok ? 0 : 3;
}
