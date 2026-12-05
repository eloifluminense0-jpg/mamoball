#import "MBAimLine.h"
#import <QuartzCore/QuartzCore.h>
#include <dlfcn.h>
#include <math.h>
#include <stdint.h>

static const char *kBallClassName        = "Ball";
static const char *kLocalPlayerClassName = "PlayerController";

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

- (void)start {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self.overlayWindow) {
            CGRect bounds = UIScreen.mainScreen.bounds;
            self.overlayWindow = [[MBAimPassthroughWindow alloc] initWithFrame:bounds];
            self.overlayWindow.windowLevel = UIWindowLevelAlert + 15.0;
            self.overlayWindow.backgroundColor = UIColor.clearColor;
            self.overlayWindow.userInteractionEnabled = NO;

            UIViewController *vc = [[UIViewController alloc] init];
            vc.view.backgroundColor = UIColor.clearColor;
            vc.view.userInteractionEnabled = NO;
            self.overlayWindow.rootViewController = vc;

            self.trajectoryLayer = [CAShapeLayer layer];
            self.trajectoryLayer.fillColor = UIColor.clearColor.CGColor;
            self.trajectoryLayer.strokeColor = [UIColor colorWithRed:0.15 green:0.95 blue:0.55 alpha:0.88].CGColor;
            self.trajectoryLayer.lineWidth = 2.5;
            self.trajectoryLayer.lineDashPattern = @[@8, @5];
            self.trajectoryLayer.lineCap = kCALineCapRound;
            [vc.view.layer addSublayer:self.trajectoryLayer];

            self.impactDotLayer = [CAShapeLayer layer];
            self.impactDotLayer.fillColor = [UIColor colorWithRed:1.0 green:0.35 blue:0.25 alpha:0.95].CGColor;
            [vc.view.layer addSublayer:self.impactDotLayer];

            self.overlayWindow.hidden = NO;
        }

        if (!self.displayLink) {
            self.displayLink = [CADisplayLink displayLinkWithTarget:self selector:@selector(onFrame:)];
            [self.displayLink addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
        }
    });
}

- (void)stop {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self.displayLink invalidate];
        self.displayLink = nil;
        self.trajectoryLayer.path = nil;
        self.impactDotLayer.path = nil;
    });
}

- (BOOL)readWorldPosForObject:(Il2CppObject *)unityComponent outPos:(MVec3 *)outPos {
    if (!unityComponent || !outPos) return NO;

    static Il2CppClass *compClass = NULL;
    static const MethodInfo *getTransformMethod = NULL;
    static Il2CppClass *transClass = NULL;
    static const MethodInfo *getPosMethod = NULL;

    if (!compClass) {
        compClass = FindUnityClass("UnityEngine", "Component");
        if (compClass) {
            PropertyInfo *p = p_get_prop(compClass, "transform");
            if (p) getTransformMethod = p_prop_get_method(p);
        }
        transClass = FindUnityClass("UnityEngine", "Transform");
        if (transClass) {
            PropertyInfo *p = p_get_prop(transClass, "position");
            if (p) getPosMethod = p_prop_get_method(p);
        }
    }
    if (!getTransformMethod || !getPosMethod) return NO;

    Il2CppObject *exc = NULL;
    Il2CppObject *transform = p_runtime_invoke(getTransformMethod, unityComponent, NULL, &exc);
    if (!transform || exc) return NO;

    Il2CppObject *boxedVec = p_runtime_invoke(getPosMethod, transform, NULL, &exc);
    if (!boxedVec || exc) return NO;

    *outPos = *(MVec3 *)p_unbox(boxedVec);
    return YES;
}

- (BOOL)worldToScreen:(MVec3)worldPos outScreen:(CGPoint *)outScreen {
    static Il2CppClass *camClass = NULL;
    static const MethodInfo *getMainCam = NULL;
    static const MethodInfo *worldToScreenMethod = NULL;

    if (!camClass) {
        camClass = FindUnityClass("UnityEngine", "Camera");
        if (camClass) {
            PropertyInfo *mainProp = p_get_prop(camClass, "main");
            if (mainProp) getMainCam = p_prop_get_method(mainProp);
            worldToScreenMethod = p_get_method(camClass, "WorldToScreenPoint", 1);
        }
    }
    if (!getMainCam || !worldToScreenMethod) return NO;

    Il2CppObject *exc = NULL;
    Il2CppObject *cam = p_runtime_invoke(getMainCam, NULL, NULL, &exc);
    if (!cam || exc) return NO;

    void *args[1] = { &worldPos };
    Il2CppObject *boxed = p_runtime_invoke(worldToScreenMethod, cam, args, &exc);
    if (!boxed || exc) return NO;

    MVec3 sp = *(MVec3 *)p_unbox(boxed);
    if (sp.z < 0.0f) return NO;

    CGRect bounds = self.overlayWindow.bounds;
    CGFloat scale = UIScreen.mainScreen.scale;
    CGFloat uiX = sp.x / scale;
    CGFloat uiY = bounds.size.height - (sp.y / scale);

    if (uiX > bounds.size.width * 1.2 || uiY < -bounds.size.height * 0.2) {
        uiX = sp.x;
        uiY = bounds.size.height - sp.y;
    }

    *outScreen = CGPointMake(uiX, uiY);
    return YES;
}

- (Il2CppObject *)findFirstInstanceOfClass:(Il2CppClass *)klass {
    if (!klass) return NULL;
    static Il2CppClass *objClass = NULL;
    static const MethodInfo *findMethod = NULL;

    if (!objClass) {
        objClass = FindUnityClass("UnityEngine", "Object");
        if (objClass) {
            findMethod = p_get_method(objClass, "FindObjectOfType", 1);
        }
    }
    if (!findMethod || !p_class_get_type || !p_type_get_object) return NULL;

    const Il2CppType *t = p_class_get_type(klass);
    Il2CppObject *typeObj = p_type_get_object(t);
    if (!typeObj) return NULL;

    void *args[1] = { typeObj };
    Il2CppObject *exc = NULL;
    return p_runtime_invoke(findMethod, NULL, args, &exc);
}

- (void)onFrame:(CADisplayLink *)link {
    if (!self.enabled || !InitIl2Cpp()) {
        self.trajectoryLayer.path = nil;
        self.impactDotLayer.path = nil;
        return;
    }

    self.overlayWindow.frame = UIScreen.mainScreen.bounds;

    static Il2CppClass *ballClass = NULL;
    static Il2CppClass *playerClass = NULL;
    if (!ballClass) ballClass = FindUnityClass("", kBallClassName);
    if (!playerClass) playerClass = FindUnityClass("", kLocalPlayerClassName);

    Il2CppObject *ballObj = [self findFirstInstanceOfClass:ballClass];
    if (!ballObj) {
        self.trajectoryLayer.path = nil;
        self.impactDotLayer.path = nil;
        self.hasLastSample = NO;
        return;
    }

    MVec3 ballWorld = {0};
    if (![self readWorldPosForObject:ballObj outPos:&ballWorld]) return;

    CGPoint ballScreen = CGPointZero;
    if (![self worldToScreen:ballWorld outScreen:&ballScreen]) return;

    CFTimeInterval now = link.timestamp;
    CGVector dir = CGVectorMake(0, 0);
    CGFloat speedWorld = 0.0;

    if (self.hasLastSample && (now - self.lastSampleTime) > 0.001 && (now - self.lastSampleTime) < 0.25) {
        double dt = now - self.lastSampleTime;
        double vx = (ballWorld.x - self.lastBallWorldPos.x) / dt;
        double vy = (ballWorld.y - self.lastBallWorldPos.y) / dt;
        speedWorld = hypot(vx, vy);

        if (speedWorld > 0.35) {
            MVec3 futureWorld = { (float)(ballWorld.x + vx * 0.1), (float)(ballWorld.y + vy * 0.1), ballWorld.z };
            CGPoint futureScreen = CGPointZero;
            if ([self worldToScreen:futureWorld outScreen:&futureScreen]) {
                CGFloat dx = futureScreen.x - ballScreen.x;
                CGFloat dy = futureScreen.y - ballScreen.y;
                CGFloat len = hypot(dx, dy);
                if (len > 0.001) {
                    dir = CGVectorMake(dx / len, dy / len);
                }
            }
        }
    }

    self.lastBallWorldPos = ballWorld;
    self.lastSampleTime = now;
    self.hasLastSample = YES;

    if (hypot(dir.dx, dir.dy) < 0.1) {
        Il2CppObject *playerObj = [self findFirstInstanceOfClass:playerClass];
        MVec3 playerWorld = {0};
        CGPoint playerScreen = CGPointZero;
        if (playerObj &&
            [self readWorldPosForObject:playerObj outPos:&playerWorld] &&
            [self worldToScreen:playerWorld outScreen:&playerScreen]) {
            CGFloat dx = ballScreen.x - playerScreen.x;
            CGFloat dy = ballScreen.y - playerScreen.y;
            CGFloat dist = hypot(dx, dy);
            if (dist > 4.0 && dist < 130.0) {
                dir = CGVectorMake(dx / dist, dy / dist);
            }
        }
    }

    if (hypot(dir.dx, dir.dy) < 0.1) {
        self.trajectoryLayer.path = nil;
        self.impactDotLayer.path = nil;
        return;
    }

    [self drawPredictedPathFrom:ballScreen direction:dir];
}

- (void)drawPredictedPathFrom:(CGPoint)start direction:(CGVector)dir {
    CGRect screen = self.overlayWindow.bounds;
    CGRect arena = CGRectMake(
        screen.size.width  * self.normalizedArenaBounds.origin.x,
        screen.size.height * self.normalizedArenaBounds.origin.y,
        screen.size.width  * self.normalizedArenaBounds.size.width,
        screen.size.height * self.normalizedArenaBounds.size.height
    );

    UIBezierPath *path = [UIBezierPath bezierPath];
    [path moveToPoint:start];

    CGPoint curr = start;
    CGVector v = dir;
    CGFloat remaining = self.maxTrajectoryLength;
    CGPoint lastPoint = start;

    for (NSInteger bounce = 0; bounce <= self.maxBounces && remaining > 5.0; bounce++) {
        CGFloat tMin = remaining;
        BOOL hitX = NO;
        BOOL hitY = NO;

        if (v.dx > 0.0001) {
            CGFloat t = (CGRectGetMaxX(arena) - curr.x) / v.dx;
            if (t > 1.0 && t < tMin) { tMin = t; hitX = YES; hitY = NO; }
        } else if (v.dx < -0.0001) {
            CGFloat t = (CGRectGetMinX(arena) - curr.x) / v.dx;
            if (t > 1.0 && t < tMin) { tMin = t; hitX = YES; hitY = NO; }
        }

        if (v.dy > 0.0001) {
            CGFloat t = (CGRectGetMaxY(arena) - curr.y) / v.dy;
            if (t > 1.0 && t < tMin) { tMin = t; hitX = NO; hitY = YES; }
        } else if (v.dy < -0.0001) {
            CGFloat t = (CGRectGetMinY(arena) - curr.y) / v.dy;
            if (t > 1.0 && t < tMin) { tMin = t; hitX = NO; hitY = YES; }
        }

        CGPoint next = CGPointMake(curr.x + v.dx * tMin, curr.y + v.dy * tMin);
        [path addLineToPoint:next];
        lastPoint = next;
        remaining -= tMin;
        curr = next;

        if (hitX) v.dx = -v.dx;
        if (hitY) v.dy = -v.dy;
        if (!hitX && !hitY) break;
    }

    self.trajectoryLayer.path = path.CGPath;

    UIBezierPath *dot = [UIBezierPath bezierPathWithArcCenter:lastPoint radius:5.0 startAngle:0 endAngle:M_PI * 2.0 clockwise:YES];
    self.impactDotLayer.path = dot.CGPath;
}

@end
