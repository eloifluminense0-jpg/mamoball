#import "MBAimLine.h"
#import <QuartzCore/QuartzCore.h>
#import <dlfcn.h>
#import <math.h>
#import <strings.h>

typedef struct Il2CppDomain Il2CppDomain;
typedef struct Il2CppAssembly Il2CppAssembly;
typedef struct Il2CppImage Il2CppImage;
typedef struct Il2CppClass Il2CppClass;
typedef struct FieldInfo FieldInfo;
typedef struct MethodInfo { void *methodPointer; } MethodInfo;
typedef struct { float x, y, z; } V3;

// ---------------- ajustes ----------------
static const CGFloat kBallRadiusPx   = 13.0;
static const CGFloat kInsetTop       = 95.0;
static const CGFloat kInsetBottom    = 95.0;
static const CGFloat kInsetLeft      = 4.0;
static const CGFloat kInsetRight     = 4.0;
static const CGFloat kGoalMouthRatio = 0.34;
static const float   kFriction       = 0.42f;
static const float   kRestitution    = 0.90f;
static const float   kBaseSpeed      = 760.0f;
static const float   kPowerSpeed     = 900.0f;
static const float   kPowerRampMs    = 260.0f;
static const int     kMaxSteps       = 900;
static const int     kMaxBounces     = 5;
static const float   kDt             = 1.0f / 120.0f;
static const BOOL    kInvertAim      = NO;
static const size_t  kOffCachedPtr   = 0x10;

// ---------------- il2cpp ----------------
static Il2CppDomain *(*p_dget)(void);
static const Il2CppAssembly **(*p_dgeta)(const Il2CppDomain *, size_t *);
static const Il2CppImage *(*p_aimg)(const Il2CppAssembly *);
static Il2CppClass *(*p_cfn)(const Il2CppImage *, const char *, const char *);
static FieldInfo *(*p_cffn)(Il2CppClass *, const char *);
static const MethodInfo *(*p_cmfn)(Il2CppClass *, const char *, int);
static void (*p_fsgv)(FieldInfo *, void *);
static size_t (*p_fgo)(FieldInfo *);

static void *Sym(const char *n) {
    void *s = dlsym(RTLD_DEFAULT, n);
    if (s) return s;
    void *uf = dlopen("UnityFramework.framework/UnityFramework", RTLD_LAZY | RTLD_NOLOAD);
    if (!uf) uf = dlopen("@rpath/UnityFramework.framework/UnityFramework", RTLD_
