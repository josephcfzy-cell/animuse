// Runtime-only Linux images need not carry a compiler SDK for librsvg.
// Opaque handles and the published C ABI for librsvg >= 2.46 / Cairo.
// See docs/FRAME-DELIVERY.md for upstream declarations.
#include <stdint.h>
#include <stddef.h>
typedef struct { double x, y, width, height; } FrameViewport;
void *rsvg_handle_new_from_data(const uint8_t *data, size_t length, void **error);
int rsvg_handle_render_document(void *handle, void *cr, const FrameViewport *viewport, void **error);
void g_object_unref(void *object);
void *cairo_image_surface_create_for_data(uint8_t *data, int format, int width, int height, int stride);
void *cairo_image_surface_create_from_png_stream(int (*reader)(void *, uint8_t *, unsigned int), void *state);
int cairo_image_surface_get_width(void *surface);
int cairo_image_surface_get_height(void *surface);
int cairo_surface_status(void *surface);
void cairo_surface_flush(void *surface);
void cairo_surface_destroy(void *surface);
void *cairo_create(void *surface);
int cairo_status(void *cr);
void cairo_destroy(void *cr);

