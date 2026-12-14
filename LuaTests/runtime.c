// Standalone host regression for the boundary between Lua and the app.
// This file is never part of the application target.
#include "AnimuseLua.h"
#include <assert.h>
#include <string.h>
#include <stdio.h>
#include <time.h>

static double read_channel(void *context, int32_t id, int32_t channel, int32_t frame, int32_t query) {
    assert(id == 1 && channel == 0 && frame == 0);
    if (context) {
        const struct timespec pause = {0,450000000};
        (void)nanosleep(&pause,NULL);
    }
    return query == 2 ? 1 : 62;
}
static AMLScene *start(void) {
    AMLScene *scene = aml_create();
    assert(scene);
    assert(aml_push_target(scene,2,"star",1,1,1,0,0)==1);
    assert(aml_push_target(scene,3,"camera",1,1,1,0,3)==2);
    return scene;
}
static void expect_error(const char *source, const char *reason, void *context) {
    AMLScene *s = start();
    assert(aml_run(s,source,strlen(source),24,47,0,context,read_channel)<0);
    assert(strstr(aml_error(s),reason)!=NULL);
    assert(!aml_edit(s,0));
    aml_dispose(s);
}
int main(void) {
    const char *source =
        "local a=animuse; assert(a.camera.has3D); assert(a.layers[1].name=='star');"
        "assert(a.canKey(1,'x')); local value=a.get(1,'x',0);"
        "for i=0,47 do a.key(1,'x',i,i+value) end; a.marker(3,'OK');"
        "a.bezier(2,'yaw',1,1.1,0.4,0.9,0.6,0.2)";
    for (int n=0; n<40; ++n) {
        AMLScene *s = start();
        assert(aml_run(s,source,strlen(source),24,47,0,NULL,read_channel)==50);
        assert(!aml_edit(s,-1) && !aml_edit(s,50));
        for (int frame=0; frame<48; ++frame) {
            const AMLEdit *e=aml_edit(s,frame);
            assert(e && e->operation==1 && e->frame==frame && e->target==1 && e->value==frame+62);
            assert(strcmp(aml_text(e),"linear")==0);
        }
        assert(strcmp(aml_text(aml_edit(s,48)),"OK")==0);
        assert(aml_edit(s,49)->operation==7 && aml_edit(s,49)->y2==0.2);
        assert(aml_run(s,source,strlen(source),24,47,0,NULL,read_channel)<0);
        aml_dispose(s);
    }
    int slow = 1;
    expect_error("animuse.marker(0,'test'); animuse.get(1,'x',0)","time limit",&slow);
    expect_error("animuse.marker(0,'test'); while true do end","instruction limit",NULL);
    expect_error("local s='x'; for i=1,26 do s=s..s end","memory limit",NULL);
    expect_error("for i=1,4097 do animuse.marker(0,'test') end","edit limit",NULL);
    expect_error("animuse.key()","expected",NULL);
    expect_error("animuse.bezier(1,'x',0,50)","wrong number",NULL);
    expect_error("assert(io == nil and debug == nil); require('os')","nil value",NULL);
    expect_error("\x1bLua","binary",NULL);
    puts("PASS Lua/C sanitizer: 40 fresh VMs, protected callbacks, time/CPU/heap/output caps, API guards.");
    return 0;
}
