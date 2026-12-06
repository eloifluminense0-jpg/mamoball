#import "MBAimLine.h"
#import <QuartzCore/QuartzCore.h>
#import <dlfcn.h>
#import <math.h>
#include <strings.h>

#ifndef RTLD_LAZY
#define RTLD_LAZY 0x1
#endif
#ifndef RTLD_NOLOAD
#define RTLD_NOLOAD 0x10
#endif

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
    if (!uf) uf = dlopen("@rpath/UnityFramework.framework/UnityFramework", RTLD_LAZY | RTLD_NOLOAD);
    return uf ? dlsym(uf, n) : NULL;
}

static BOOL LoadSymbols(void) {
    static BOOL done = NO;
    if (done) return YES;
    p_dget  = (Il2CppDomain *(*)(void))Sym("il2cpp_domain_get");
    p_dgeta = (const Il2CppAssembly **(*)(const Il2CppDomain *, size_t *))Sym("il2cpp_domain_get_assemblies");
    p_aimg  = (const Il2CppImage *(*)(const Il2CppAssembly *))Sym("il2cpp_assembly_get_image");
    p_cfn   = (Il2CppClass *(*)(const Il2CppImage *, const char *, const char *))Sym("il2cpp_class_from_name");
    p_cffn  = (FieldInfo *(*)(Il2CppClass *, const char *))Sym("il2cpp_class_get_field_from_name");
    p_cmfn  = (const MethodInfo *(*)(Il2CppClass *, const char *, int))Sym("il2cpp_class_get_method_from_name");
    p_fsgv  = (void (*)(FieldInfo *, void *))Sym("il2cpp_field_static_get_value");
    p_fgo   = (size_t (*)(FieldInfo *))Sym("il2cpp_field_get_offset");
    done = p_dget && p_dgeta && p_aimg && p_cfn && p_cffn && p_cmfn && p_fsgv;
    return done;
}

static Il2CppClass *FindKlass(const char *name) {
    if (!p_dget || !p_dgeta || !p_aimg || !p_cfn) return NULL;
    size_t n = 0;
    const Il2CppAssembly **a = p_dgeta(p_dget(), &n);
    if (!a) return NULL;
    for (size_t i = 0; i < n; i++) {
        const Il2CppImage *img = p_aimg(a[i]);
        if (!img) continue;
        Il2CppClass *k = p_cfn(img, "", name);
        if (k) return k;
    }
    return NULL;
}

static void *InstanceOf(const char *klassName) {
    Il2CppClass *k = FindKlass(klassName);
    if (!k || !p_cffn || !p_fsgv) return NULL;
    static const char *names[] = { "instance", "Instance", "Current", "Main", "s_Instance" };
    for (int i = 0; i < 5; i++) {
        FieldInfo *f = p_cffn(k, names[i]);
        if (!f) continue;
        void *obj = NULL;
        p_fsgv(f, &obj);
        if (obj) return obj;
    }
    return NULL;
}

static inline BOOL Alive(void *o) {
    if (!o) return NO;
    return *(void **)((uint8_t *)o + kOffCachedPtr) != NULL;
}

@interface MBAimLine () {
    UIWindow *_win;
    CAShapeLayer *_line;
    CAShapeLayer *_mark;
    CAShapeLayer *_dots;
    CADisplayLink *_link;
    CGRect _field;
    BOOL _active;
    BOOL _ready;
    CFTimeInterval _activeSince;
    void *_ball;
    void *_cam;
    const MethodInfo *_ballPosM;
    const MethodInfo *_transformM;
    const MethodInfo *_getPosM;
    const MethodInfo *_camMainM;
    const MethodInfo *_w2sM;
}
- (BOOL)resolveBall;
- (BOOL)resolveCamera;
- (void)predictFrom:(CGPoint)start dir:(CGPoint)dir speed:(float)speed;
@end

@implementation MBAimLine

+ (instancetype)shared {
    static MBAimLine *s;
    static dispatch_once_t o;
    dispatch_once(&o, ^{ s = [MBAimLine new]; });
    return s;
}

#pragma mark - resolucao

- (BOOL)resolveBall {
    if (!LoadSymbols()) return NO;
    _ballPosM = NULL;
    _transformM = NULL;
    _getPosM = NULL;

    static const char *classes[] = { "Ball", "Puck", "GameBall", "BallController", "MatchBall", "Disc" };
    for (int c = 0; c < 6 && !_ball; c++) {
        _ball = InstanceOf(classes[c]);
        if (!_ball) continue;
        Il2CppClass *k = FindKlass(classes[c]);
        if (!k) continue;
        static const char *posNames[] = { "position", "mPosition", "pos", "mPos", "ballPosition" };
        for (int p = 0; p < 5 && !_ballPosM; p++) {
            _ballPosM = p_cmfn(k, posNames[p], 0);
        }
        if (!_ballPosM) _transformM = p_cmfn(k, "get_transform", 0);
    }
    if (!_ball) return NO;

    if (!_ballPosM && _transformM) {
        Il2CppClass *tf = FindKlass("Transform");
        if (tf) _getPosM = p_cmfn(tf, "get_position", 0);
    }
    return _ballPosM || (_transformM && _getPosM);
}

- (BOOL)resolveCamera {
    if (_cam && Alive(_cam)) return YES;
    if (!LoadSymbols()) return NO;
    size_t n = 0;
    const Il2CppAssembly **a = p_dgeta(p_dget(), &n);
    if (!a) return NO;
    Il2CppClass *cam = NULL;
    for (size_t i = 0; i < n && !cam; i++) {
        const Il2CppImage *img = p_aimg(a[i]);
        if (img) cam = p_cfn(img, "UnityEngine", "Camera");
    }
    if (!cam) return NO;
    _camMainM = p_cmfn(cam, "get_main", 0);
    _w2sM = p_cmfn(cam, "WorldToScreenPoint", 1);
    if (!_camMainM || !_camMainM->methodPointer || !_w2sM) return NO;
    _cam = ((void *(*)(const MethodInfo *))_camMainM->methodPointer)(_camMainM);
    return _cam != NULL;
}

#pragma mark - overlay

- (void)start {
    if (_win) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        CGRect b = [UIScreen mainScreen].bounds;
        self->_win = [[UIWindow alloc] initWithFrame:b];
        self->_win.windowLevel = UIWindowLevelAlert + 15;
        self->_win.backgroundColor = UIColor.clearColor;
        self->_win.userInteractionEnabled = NO;
        self->_win.rootViewController = [UIViewController new];
        self->_win.hidden = NO;

        self->_line = [CAShapeLayer layer];
        self->_line.strokeColor = [UIColor colorWithRed:0.2 green:1.0 blue:0.55 alpha:0.95].CGColor;
        self->_line.fillColor = NULL;
        self->_line.lineWidth = 3.0;
        self->_line.lineCap = kCALineCapRound;
        self->_line.shadowColor = self->_line.strokeColor;
        self->_line.shadowOpacity = 0.9;
        self->_line.shadowRadius = 5.0;
        [self->_win.layer addSublayer:self->_line];

        self->_dots = [CAShapeLayer layer];
        self->_dots.fillColor = [UIColor colorWithRed:0.2 green:1.0 blue:0.55 alpha:0.85].CGColor;
        [self->_win.layer addSublayer:self->_dots];

        self->_mark = [CAShapeLayer layer];
        self->_mark.strokeColor = [UIColor yellowColor].CGColor;
        self->_mark.fillColor = NULL;
        self->_mark.lineWidth = 2.5;
        [self->_win.layer addSublayer:self->_mark];

        self->_field = CGRectMake(kInsetLeft, kInsetTop,
                                  b.size.width - kInsetLeft - kInsetRight,
                                  b.size.height - kInsetTop - kInsetBottom);

        self->_link = [CADisplayLink displayLinkWithTarget:self selector:@selector(tick:)];
        [self->_link addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
        self->_link.paused = YES;
    });
}

- (void)stop {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self->_link invalidate];
        self->_link = nil;
        self->_win.hidden = YES;
        self->_win = nil;
        self->_active = NO;
    });
}

- (void)hide {
    if (!_active) return;
    _active = NO;
    _link.paused = YES;
    _line.path = NULL;
    _mark.path = NULL;
    _dots.path = NULL;
}

#pragma mark - entrada

- (void)updateWithTouchX:(float)touchX touchY:(float)touchY {
    if (!LoadSymbols()) return;

    if (!Alive(_ball)) {
        _ball = NULL;
        _ready = NO;
    }
    if (!_ready) {
        if (![self resolveBall]) return;
        [self resolveCamera];
        _ready = YES;
    }
    if (![self resolveCamera]) return;

    V3 wp = { 0, 0, 0 };
    if (_ballPosM && _ballPosM->methodPointer) {
        wp = ((V3 (*)(void *, const MethodInfo *))_ballPosM->methodPointer)(_ball, _ballPosM);
    } else if (_transformM && _transformM->methodPointer && _getPosM && _getPosM->methodPointer) {
        void *tf = ((void *(*)(void *, const MethodInfo *))_transformM->methodPointer)(_ball, _transformM);
        if (!tf) return;
        wp = ((V3 (*)(void *, const MethodInfo *))_getPosM->methodPointer)(tf, _getPosM);
    } else {
        return;
    }

    CGFloat scale = [UIScreen mainScreen].scale;
    CGFloat h = [UIScreen mainScreen].bounds.size.height;
    V3 sp = ((V3 (*)(void *, V3, const MethodInfo *))_w2sM->methodPointer)(_cam, wp, _w2sM);

    CGPoint ball = CGPointMake(sp.x / scale, h - sp.y / scale);
    CGPoint touch = CGPointMake(touchX, h - touchY);

    CGFloat dx = touch.x - ball.x;
    CGFloat dy = touch.y - ball.y;
    CGFloat len = hypot(dx, dy);
    if (len < 8.0) return;
    if (kInvertAim) { dx = -dx; dy = -dy; }

    if (!_active) {
        _active = YES;
        _activeSince = CACurrentMediaTime();
        _link.paused = NO;
    }

    float power = fminf(1.0f, (float)((CACurrentMediaTime() - _activeSince) * 1000.0 / kPowerRampMs));
    [self predictFrom:ball dir:CGPointMake(dx / len, dy / len)
                speed:kBaseSpeed + kPowerSpeed * power];
}

#pragma mark - predicao

- (void)predictFrom:(CGPoint)start dir:(CGPoint)dir speed:(float)speed {
    CGFloat r = kBallRadiusPx;
    CGFloat minX = CGRectGetMinX(_field) + r, maxX = CGRectGetMaxX(_field) - r;
    CGFloat minY = CGRectGetMinY(_field) + r, maxY = CGRectGetMaxY(_field) - r;
    CGFloat mouth = CGRectGetWidth(_field) * kGoalMouthRatio;
    CGFloat cx = CGRectGetMidX(_field);

    CGPoint p = start;
    CGPoint v = CGPointMake(dir.x * speed, dir.y * speed);

    UIBezierPath *path = [UIBezierPath bezierPath];
    UIBezierPath *dots = [UIBezierPath bezierPath];
    [path moveToPoint:p];
    int bounces = 0;
    CGPoint end = p;
    BOOL goal = NO;

    for (int i = 0; i < kMaxSteps; i++) {
        p.x += v.x * kDt;
        p.y += v.y * kDt;
        float f = powf(kFriction, kDt);
        v.x *= f;
        v.y *= f;

        if (p.x < minX) { p.x = minX; v.x = -v.x * kRestitution; bounces++; }
        if (p.x > maxX) { p.x = maxX; v.x = -v.x * kRestitution; bounces++; }

        BOOL inMouth = fabs(p.x - cx) < mouth * 0.5;
        if (!inMouth) {
            if (p.y < minY) { p.y = minY; v.y = -v.y * kRestitution; bounces++; }
            if (p.y > maxY) { p.y = maxY; v.y = -v.y * kRestitution; bounces++; }
        } else if (p.y < minY - r || p.y > maxY + r) {
            end = p;
            goal = YES;
            break;
        }

        [path addLineToPoint:p];
        if (bounces > 0 && bounces <= kMaxBounces) {
            [dots appendPath:[UIBezierPath bezierPathWithArcCenter:p radius:3.0
                                                         startAngle:0 endAngle:M_PI * 2 clockwise:YES]];
        }
        end = p;
        if (bounces > kMaxBounces || hypot(v.x, v.y) < 22) break;
    }

    _line.strokeColor = goal
        ? [UIColor colorWithRed:1.0 green:0.85 blue:0.2 alpha:0.95].CGColor
        : [UIColor colorWithRed:0.2 green:1.0 blue:0.55 alpha:0.95].CGColor;
    _line.path = path.CGPath;
    _dots.path = dots.CGPath;

    UIBezierPath *x = [UIBezierPath bezierPath];
    [x moveToPoint:CGPointMake(end.x - 10, end.y)];
    [x addLineToPoint:CGPointMake(end.x + 10, end.y)];
    [x moveToPoint:CGPointMake(end.x, end.y - 10)];
    [x addLineToPoint:CGPointMake(end.x, end.y + 10)];
    _mark.path = x.CGPath;
}

- (void)tick:(CADisplayLink *)link { (void)link; }

#pragma mark - dump

- (void)dumpCandidates {
    if (!LoadSymbols()) {
        NSLog(@"[MBAim] il2cpp symbols missing");
        return;
    }
    size_t (*ccount)(const Il2CppImage *) = (size_t (*)(const Il2CppImage *))Sym("il2cpp_image_get_class_count");
    Il2CppClass *(*cget)(const Il2CppImage *, size_t) = (Il2CppClass *(*)(const Il2CppImage *, size_t))Sym("il2cpp_image_get_class");
    const char *(*cname)(Il2CppClass *) = (const char *(*)(Il2CppClass *))Sym("il2cpp_class_get_name");
    void *(*cfields)(Il2CppClass *, void **) = (void *(*)(Il2CppClass *, void **))Sym("il2cpp_class_get_fields");
    const char *(*fname)(FieldInfo *) = (const char *(*)(FieldInfo *))Sym("il2cpp_field_get_name");
    if (!ccount || !cget || !cname || !cfields || !fname) {
        NSLog(@"[MBAim] dump symbols missing");
        return;
    }

    size_t n = 0;
    const Il2CppAssembly **asms = p_dgeta(p_dget(), &n);
    if (!asms) return;
    for (size_t i = 0; i < n; i++) {
        const Il2CppImage *img = p_aimg(asms[i]);
        if (!img) continue;
        size_t cn = ccount(img);
        for (size_t j = 0; j < cn; j++) {
            Il2CppClass *k = cget(img, j);
            if (!k) continue;
            const char *kn = cname(k);
            if (!kn) continue;
            if (!strcasestr(kn, "ball") && !strcasestr(kn, "puck") &&
                !strcasestr(kn, "field") && !strcasestr(kn, "arena") &&
                !strcasestr(kn, "pitch") && !strcasestr(kn, "player") &&
                !strcasestr(kn, "disc")) continue;
            NSLog(@"[MBAim] CLASS %s", kn);
            void *it = NULL;
            FieldInfo *f;
            while ((f = (FieldInfo *)cfields(k, &it))) {
                NSLog(@"[MBAim]    %s @0x%zx", fname(f), p_fgo ? p_fgo(f) : 0);
            }
        }
    }
    NSLog(@"[MBAim] dump done");
}

@end
