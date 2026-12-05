#import "MBAimLine.h"
#import <QuartzCore/QuartzCore.h>
#include <dlfcn.h>
#include <math.h>
#include <stdint.h>

// ============================================================================
// AJUSTE ESTES NOMES CONFORME O SEU dump.cs (Il2CppDumper)
// ============================================================================
static const char *kBallClassName        = "Ball";             // Ex: "Ball", "BallController", "MatchBall"
static const char *kLocalPlayerClassName = "PlayerController"; // Ex: "Player", "LocalPlayer"
// ============================================================================

typedef struct Il2CppDomain Il2CppDomain;
typedef struct Il2CppAssembly Il2CppAssembly;
typedef struct Il2CppImage Il2CppImage;
typedef struct Il2CppClass Il2CppClass;
typedef struct Il2CppObject Il2CppObject;
typedef struct Il2CppType Il2CppType;
typedef struct FieldInfo FieldInfo;
typedef struct PropertyInfo PropertyInfo;
typedef struct MethodInfo { void *methodPointer; } MethodInfo;

typedef struct { float x, y, z; } MVec3;

typedef Il2CppDomain *(*il2cpp_domain_get_t)(void);
typedef const Il2CppAssembly **(*il2cpp_domain_get_assemblies_t)(const Il2CppDomain *, size_t *);
typedef const Il2CppImage *(*il2cpp_assembly_get_image_t)(const Il2CppAssembly *);
typedef Il2CppClass *(*il2cpp_class_from_name_t)(const Il2CppImage *, const char *, const char *);
typedef const Il2CppType *(*il2cpp_class_get_type_t)(Il2CppClass *);
typedef Il2CppObject *(*il2cpp_type_get_object_t)(const Il2CppType *);
typedef PropertyInfo *(*il2cpp_class_get_property_from_name_t)(Il2CppClass *, const char *);
typedef const MethodInfo *(*il2cpp_property_get_get_method_t)(PropertyInfo *);
typedef const MethodInfo *(*il2cpp_class_get_method_from_name_t)(Il2CppClass *, const char *, int);
typedef Il2CppObject *(*il2cpp_runtime_invoke_t)(const MethodInfo *, void *, void **, Il2CppObject **);
typedef void *(*il2cpp_object_unbox_t)(Il2CppObject *);

static il2cpp_domain_get_t p_domain_get;
static il2cpp_domain_get_assemblies_t p_domain_get_assemblies;
static il2cpp_assembly_get_image_t p_assembly_get_image;
static il2cpp_class_from_name_t p_class_from_name;
static il2cpp_class_get_type_t p_class_get_type;
static il2cpp_type_get_object_t p_type_get_object;
static il2cpp_class_get_property_from_name_t p_get_prop;
static il2cpp_property_get_get_method_t p_prop_get_method;
static il2cpp_class_get_method_from_name_t p_get_method;
static il2cpp_runtime_invoke_t p_runtime_invoke;
static il2cpp_object_unbox_t p_unbox;

static void *ResolveSym(const char *name) {
    void *s = dlsym(RTLD_DEFAULT, name);
    if (!s) {
        void *uf = dlopen("UnityFramework.framework/UnityFramework", RTLD_LAZY | RTLD_NOLOAD);
        if (!uf) uf = dlopen("@rpath/UnityFramework.framework/UnityFramework", RTLD_LAZY | RTLD_NOLOAD);
        if (uf) s = dlsym(uf, name);
    }
    return s;
}

static BOOL InitIl2Cpp(void) {
    static BOOL initialized = NO;
    if (initialized) return YES;

    p_domain_get            = (il2cpp_domain_get_t)ResolveSym("il2cpp_domain_get");
    p_domain_get_assemblies = (il2cpp_domain_get_assemblies_t)ResolveSym("il2cpp_domain_get_assemblies");
    p_assembly_get_image    = (il2cpp_assembly_get_image_t)ResolveSym("il2cpp_assembly_get_image");
    p_class_from_name       = (il2cpp_class_from_name_t)ResolveSym("il2cpp_class_from_name");
    p_class_get_type        = (il2cpp_class_get_type_t)ResolveSym("il2cpp_class_get_type");
    p_type_get_object       = (il2cpp_type_get_object_t)ResolveSym("il2cpp_type_get_object");
    p_get_prop              = (il2cpp_class_get_property_from_name_t)ResolveSym("il2cpp_class_get_property_from_name");
    p_prop_get_method       = (il2cpp_property_get_get_method_t)ResolveSym("il2cpp_property_get_get_method");
    p_get_method            = (il2cpp_class_get_method_from_name_t)ResolveSym("il2cpp_class_get_method_from_name");
    p_runtime_invoke        = (il2cpp_runtime_invoke_t)ResolveSym("il2cpp_runtime_invoke");
    p_unbox                 = (il2cpp_object_unbox_t)ResolveSym("il2cpp_object_unbox");

    initialized = (p_domain_get && p_class_from_name && p_runtime_invoke && p_unbox);
    return initialized;
}

static Il2CppClass *FindUnityClass(const char *ns, const char *name) {
    Il2CppDomain *domain = p_domain_get();
    if (!domain) return NULL;
    size_t count = 0;
    const Il2CppAssembly **assemblies = p_domain_get_assemblies(domain, &count);
    for (size_t i = 0; i < count; i++) {
        const Il2CppImage *img = p_assembly_get_image(assemblies[i]);
        if (!img) continue;
        Il2CppClass *k = p_class_from_name(img, ns ? ns : "", name);
        if (k) return k;
    }
    return NULL;
}

@interface MBAimPassthroughWindow : UIWindow
@end
@implementation MBAimPassthroughWindow
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    return nil;
}
@end

@interface MBAimLine ()
@property (nonatomic, strong) MBAimPassthroughWindow *overlayWindow;
@property (nonatomic, strong) CAShapeLayer *trajectoryLayer;
@property (nonatomic, strong) CAShapeLayer *impactDotLayer;
@property (nonatomic, strong) CADisplayLink *displayLink;

@property (nonatomic, assign) MVec3 lastBallWorldPos;
@property (nonatomic, assign) CFTimeInterval lastSampleTime;
@property (nonatomic, assign) BOOL hasLastSample;
@end

@implementation MBAimLine

+ (instancetype)shared {
    static MBAimLine *inst = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        inst = [[MBAimLine alloc] init];
        inst.enabled = YES;
        inst.normalizedArenaBounds = CGRectMake(0.06, 0.10, 0.88, 0.80);
        inst.maxBounces = 2;
        inst.maxTrajectoryLength = 520.0;
    });
    return inst;
}

- (void
