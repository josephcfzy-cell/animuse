// The compiled app contains the upstream MIT notice, including offline builds.
#include "AnimuseLua.h"
#include "Lua54/lua.h"
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

const char *aml_version(void) { return LUA_RELEASE; }
const char *aml_license(void) { return "Copyright (C) 1994-2026 Lua.org, PUC-Rio.\n\nPermission is hereby granted, free of charge, to any person obtaining\na copy of this software and associated documentation files (the\n\"Software\"), to deal in the Software without restriction, including\nwithout limitation the rights to use, copy, modify, merge, publish,\ndistribute, sublicense, and/or sell copies of the Software, and to\npermit persons to whom the Software is furnished to do so, subject to\nthe following conditions:\n\nThe above copyright notice and this permission notice shall be\nincluded in all copies or substantial portions of the Software.\n\nTHE SOFTWARE IS PROVIDED \"AS IS\", WITHOUT WARRANTY OF ANY KIND,\nEXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF\nMERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT.\nIN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY\nCLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT,\nTORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE\nSOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.\n"; }

// Only upstream Lua core is linked. No luaL_openlibs or file/OS, string
// pattern, binary loader, coroutine, package, debug or protected-call API
// is exposed. A new VM and empty global table are used for each preview.
enum { AMLTargetLimit = 1025, AMLEditLimit = 4096, AMLSourceLimit = 65536,
       AMLHeapLimit = 4*1024*1024, AMLReadLimit = 8192, AMLSteps = 1000000 };

typedef struct { char name[257]; int kind, writable, topLevel, visible, choices, flags; } AMLTarget;
struct AMLScene {
    AMLTarget targets[AMLTargetLimit];
    AMLEdit edits[AMLEditLimit];
    int nTargets, nEdits, reads, fps, denominator, last, current, ticks, used;
    size_t heap, length;
    double started;
    void *context;
    AMLSample sample;
    const char *source;
    char error[513];
};
AMLScene *aml_create(void) { return (AMLScene *)calloc(1,sizeof(AMLScene)); }
void aml_dispose(AMLScene *p) { free(p); }
int32_t aml_push_target(AMLScene *p, int32_t kind, const char *name,
                        int32_t writable, int32_t topLevel, int32_t visible,
                        int32_t choices, int32_t flags) {
    if (!p || p->used || p->nTargets>=AMLTargetLimit || !name ||
        kind < 1 || kind > 3 || strlen(name)>256) return 0;
    AMLTarget *t = &p->targets[p->nTargets++];
    memcpy(t->name,name,strlen(name)+1);
    t->kind = kind; t->writable = writable; t->topLevel = topLevel; t->visible = visible;
    t->choices = choices; t->flags = flags;
    return p->nTargets;
}
const AMLEdit *aml_edit(const AMLScene *p, int32_t index) {
    if (!p || index<0 || index>=p->nEdits || p->error[0]) return NULL;
    return &p->edits[index];
}
const char *aml_text(const AMLEdit *e) { return e ? e->text : ""; }
const char *aml_error(const AMLScene *p) { return p ? p->error : "cannot create script workspace"; }

static double elapsedClock(void) {
    struct timespec now;
    if (clock_gettime(CLOCK_MONOTONIC,&now) != 0) return 0;
    return now.tv_sec + now.tv_nsec / 1e9;
}
static void *boundedAlloc(void *ud, void *ptr, size_t old, size_t size) {
    AMLScene *p = (AMLScene *)ud;
    if (!ptr) old = 0;
    if (old > p->heap) return NULL;
    if (!size) { p->heap -= old; free(ptr); return NULL; }
    if (size > AMLHeapLimit - (p->heap-old)) return NULL;
    void *result = realloc(ptr,size);
    if (result) p->heap = p->heap - old + size;
    return result;
}
static AMLScene *owner(lua_State *L) {
    void *ud = NULL;
    (void)lua_getallocf(L,&ud);
    return (AMLScene *)ud;
}
static int fail(lua_State *L, const char *message) {
    // Constant strings only. No script-supplied format strings.
    lua_pushstring(L,message);
    return lua_error(L);
}
static void checkTime(lua_State *L, AMLScene *p) {
    double now = elapsedClock();
    if (!now || now - p->started > 0.40) fail(L,"time limit");
}
static void quota(lua_State *L, lua_Debug *unused) {
    (void)unused;
    AMLScene *p = owner(L);
    p->ticks += 500;
    if (p->ticks >= AMLSteps) fail(L,"instruction limit");
    checkTime(L,p);
}
static void arity(lua_State *L, int low, int high) {
    if (lua_gettop(L)<low || lua_gettop(L)>high) fail(L,"wrong number of arguments");
}
static double number(lua_State *L, int slot) {
    if (lua_type(L,slot) != LUA_TNUMBER) fail(L,"expected a finite number");
    double v = lua_tonumber(L,slot);
    if (!isfinite(v)) fail(L,"expected a finite number");
    return v;
}
static int integer(lua_State *L, int slot, int lo, int hi) {
    double v = number(L,slot);
    if (v<lo || v>hi || floor(v)!=v) fail(L,"integer outside allowed range");
    return (int)v;
}
static int boolean(lua_State *L, int slot) {
    if (lua_type(L,slot) != LUA_TBOOLEAN) fail(L,"expected true or false");
    return lua_toboolean(L,slot);
}
static const char *textArg(lua_State *L, int slot, size_t limit) {
    if (lua_type(L,slot) != LUA_TSTRING) fail(L,"expected a string");
    size_t length;
    const char *value=lua_tolstring(L,slot,&length);
    if (!length || length>limit || memchr(value,0,length)) fail(L,"invalid or oversized string");
    return value;
}
static int channel(lua_State *L, int id, AMLScene *p) {
    static const char *keys[] = {"x","y","rotation","scaleX","scaleY","opacity","zoom",
                                 "focus","yaw","pitch","roll","orbitYaw","orbitPitch","dolly","fov","switchIndex"};
    const char *key = textArg(L,2,16);
    const int kind = p->targets[id-1].kind;
    for (int i=0;i<(int)(sizeof(keys)/sizeof(keys[0]));++i)
        if (!strcmp(keys[i],key) &&
            ((kind==1 && i<=4) || (kind==2 && (i<=5 || i==15)) || (kind==3 && (i<2 || (i>=6 && i<=14))))) return i;
    return fail(L,"unsupported channel for target");
}
static int sample(lua_State *L) {
    AMLScene *p=owner(L);
    int query=(int)lua_tointeger(L,lua_upvalueindex(1));
    arity(L,query==2 ? 2 : 3,query==2 ? 2 : 3);
    if (++p->reads>AMLReadLimit) return fail(L,"sample limit");
    int id=integer(L,1,1,p->nTargets), ch=channel(L,id,p);
    int frame=query==2 ? 0 : integer(L,3,0,p->last);
    checkTime(L,p);
    double result=p->sample(p->context,id,ch,frame,query);
    if (!isfinite(result)) return fail(L,"unsupported or oversized input track");
    if (query) lua_pushboolean(L,result!=0);
    else lua_pushnumber(L,result);
    return 1;
}
static int emit(lua_State *L) {
    AMLScene *p=owner(L);
    if (p->nEdits>=AMLEditLimit) return fail(L,"edit limit");
    AMLEdit *e=&p->edits[p->nEdits];
    e->operation=(int)lua_tointeger(L,lua_upvalueindex(1));
    int op=e->operation;
    if (op==6) {
        arity(L,2,2);
        e->frame=integer(L,1,0,p->last);
        const char *label=textArg(L,2,192);
        memcpy(e->text,label,strlen(label)+1);
    } else {
        int id=e->target=integer(L,1,1,p->nTargets);
        const AMLTarget *t=&p->targets[id-1];
        if (!t->writable) return fail(L,"target is read-only");
        if (op==5) {
            arity(L,2,2);
            if (t->kind!=2) return fail(L,"visibility requires a layer");
            e->value=boolean(L,2);
        } else {
            e->channel=channel(L,id,p);
            if (op==3) { arity(L,3,3); e->value=boolean(L,3); }
            else {
                e->frame=integer(L,3,0,p->last);
                if (op==1) {
                    arity(L,4,5);
                    e->value=number(L,4);
                    const char *ease=lua_gettop(L)==5 ? textArg(L,5,32) : "linear";
                    memcpy(e->text,ease,strlen(ease)+1);
                } else if (op==7) {
                    arity(L,8,8);
                    e->value=number(L,4);
                    e->x1=number(L,5); e->y1=number(L,6);
                    e->x2=number(L,7); e->y2=number(L,8);
                    memcpy(e->text,"bezier",7);
                } else if (op==4) {
                    arity(L,4,4);
                    const char *color=textArg(L,4,16);
                    memcpy(e->text,color,strlen(color)+1);
                } else arity(L,3,3);
            }
        }
    }
    ++p->nEdits;
    return 0;
}
static int iterate(lua_State *L) {
    if (!lua_istable(L,1)) return fail(L,"ipairs requires a table");
    int n=integer(L,2,0,1000000)+1;
    lua_pushinteger(L,n);
    return lua_rawgeti(L,1,n)==LUA_TNIL ? 1 : 2;
}
static int ipairs(lua_State *L) {
    arity(L,1,1);
    if (!lua_istable(L,1)) return fail(L,"ipairs requires a table");
    lua_pushcfunction(L,iterate); lua_pushvalue(L,1); lua_pushinteger(L,0);
    return 3;
}
static int assertValue(lua_State *L) {
    if (!lua_toboolean(L,1)) return fail(L,"assertion failed");
    return lua_gettop(L);
}
static int valueType(lua_State *L) {
    arity(L,1,1);
    lua_pushstring(L,lua_typename(L,lua_type(L,1)));
    return 1;
}
static void fieldInt(lua_State *L, const char *key, int v) {
    lua_pushinteger(L,v); lua_setfield(L,-2,key);
}
static void fieldBool(lua_State *L, const char *key, int v) {
    lua_pushboolean(L,v); lua_setfield(L,-2,key);
}
static void fieldFn(lua_State *L, const char *name, lua_CFunction fn, int up) {
    lua_pushinteger(L,up); lua_pushcclosure(L,fn,1); lua_setfield(L,-2,name);
}
static int mathFn(lua_State *L) {
    int op=(int)lua_tointeger(L,lua_upvalueindex(1));
    arity(L,op>=11 && op<=13 ? 2 : 1,op==11 || op==12 ? 32 : (op>=10 ? 2 : 1));
    double x=number(L,1), answer=0;
    switch (op) {
        case 0: answer=sin(x); break;
        case 1: answer=cos(x); break;
        case 2: answer=tan(x); break;
        case 3: answer=fabs(x); break;
        case 4: answer=floor(x); break;
        case 5: answer=ceil(x); break;
        case 6: answer=sqrt(x); break;
        case 7: answer=exp(x); break;
        case 8: answer=x*3.14159265358979323846/180; break;
        case 9: answer=x*180/3.14159265358979323846; break;
        case 10: answer=lua_gettop(L)==1 ? atan(x) : atan2(x,number(L,2)); break;
        case 11: case 12:
            answer=x;
            for(int i=2;i<=lua_gettop(L);++i) {
                double v=number(L,i);
                if ((op==11 && v<answer) || (op==12 && v>answer)) answer=v;
            }
            break;
        case 13: answer=fmod(x,number(L,2)); break;
    }
    if (!isfinite(answer)) return fail(L,"non-finite math result");
    lua_pushnumber(L,answer);
    return 1;
}
static const char *reader(lua_State *L, void *ud, size_t *size) {
    (void)L;
    AMLScene *p=(AMLScene *)ud;
    const char *chunk=p->source;
    *size=chunk ? p->length : 0;
    p->source=NULL;
    return chunk;
}
static int script(lua_State *L) {
    AMLScene *p=owner(L);
    lua_pushcfunction(L,ipairs); lua_setglobal(L,"ipairs");
    lua_pushcfunction(L,assertValue); lua_setglobal(L,"assert");
    lua_pushcfunction(L,valueType); lua_setglobal(L,"type");
    lua_pushliteral(L,LUA_VERSION); lua_setglobal(L,"_VERSION");
    lua_createtable(L,0,16);
    const char *mathNames[]={"sin","cos","tan","abs","floor","ceil","sqrt","exp","rad","deg","atan","min","max","fmod"};
    for (int i=0;i<14;++i) fieldFn(L,mathNames[i],mathFn,i);
    lua_pushnumber(L,3.14159265358979323846); lua_setfield(L,-2,"pi");
    lua_setglobal(L,"math");

    lua_createtable(L,0,16);  // a logical scene, not live application storage
    const int numerator=p->denominator==1001 ? p->fps*1000 : p->fps;
    fieldInt(L,"fpsNumerator",numerator);
    fieldInt(L,"fpsDenominator",p->denominator);
    if (p->denominator==1) fieldInt(L,"fps",p->fps);
    else { lua_pushnumber(L,(double)numerator/p->denominator); lua_setfield(L,-2,"fps"); }
    fieldInt(L,"last",p->last); fieldInt(L,"frame",p->current);
    const char *actions[]={"key","remove","mute","label","visible","marker","bezier"};
    for (int i=0;i<7;++i) fieldFn(L,actions[i],emit,i+1);
    fieldFn(L,"get",sample,0); fieldFn(L,"hasKey",sample,1); fieldFn(L,"canKey",sample,2);
    for (int kind=1;kind<=3;++kind) {
        if (kind!=3) lua_newtable(L);
        int entry=0;
        for (int i=0;i<p->nTargets;++i) {
            const AMLTarget *t=&p->targets[i];
            if (t->kind!=kind) continue;
            lua_createtable(L,0,7);
            fieldInt(L,"id",i+1);
            lua_pushstring(L,t->name); lua_setfield(L,-2,"name");
            fieldBool(L,"writable",t->writable);
            fieldBool(L,"topLevel",t->topLevel);
            if (kind==2) {
                fieldBool(L,"visible",t->visible);
                fieldInt(L,"choices",t->choices);
                fieldBool(L,"cel",t->flags & 1);
            }
            if (kind==3) {
                fieldBool(L,"hasDepth",t->flags & 1);
                fieldBool(L,"has3D",t->flags & 2);
                lua_setfield(L,-2,"camera");
                break;
            }
            lua_rawseti(L,-2,++entry);
        }
        if (kind!=3) lua_setfield(L,-2,kind==1 ? "bones" : "layers");
    }
    lua_setglobal(L,"animuse");
    if (lua_load(L,reader,p,"=Animuse","t")!=LUA_OK) return lua_error(L);
    checkTime(L,p);
    lua_sethook(L,quota,LUA_MASKCOUNT,500);
    lua_call(L,0,0);
    checkTime(L,p);
    return 0;
}
int32_t aml_run(AMLScene *p, const char *source, size_t length, int32_t fps,
                int32_t last, int32_t current, void *context, AMLSample sampleFn) {
    return aml_run_clock(p,source,length,fps,1,last,current,context,sampleFn);
}
int32_t aml_run_clock(AMLScene *p, const char *source, size_t length, int32_t fps,
                      int32_t denominator, int32_t last, int32_t current, void *context, AMLSample sampleFn) {
    if (denominator!=1 && (denominator!=1001 || (fps!=24 && fps!=30 && fps!=60))) return -1;
    if (!p || p->used || !source || !length || length>AMLSourceLimit ||
        memchr(source,0,length) || !sampleFn || fps<1 || fps>240 ||
        last<0 || current<0 || current>last || last>20736000) return -1;
    p->used=1;
    p->fps=fps; p->denominator=denominator; p->last=last; p->current=current;
    p->context=context; p->sample=sampleFn;
    p->source=source; p->length=length; p->started=elapsedClock();
    lua_State *L=lua_newstate(boundedAlloc,p);
    if (!L) { snprintf(p->error,sizeof(p->error),"memory limit"); return -1; }
    // Only the protected C call may allocate or raise Lua errors.
    lua_pushcfunction(L,script);
    int status=lua_pcall(L,0,0,0);
    if (status!=LUA_OK) {
        const char *reason=lua_type(L,-1)==LUA_TSTRING ? lua_tostring(L,-1) : "runtime error";
        if (status==LUA_ERRMEM) reason="memory limit";
        snprintf(p->error,sizeof(p->error),"%.510s",reason);
        p->nEdits=0;
    }
    lua_close(L);
    p->context=NULL; p->sample=NULL; p->source=NULL;
    return status==LUA_OK ? p->nEdits : -1;
}
