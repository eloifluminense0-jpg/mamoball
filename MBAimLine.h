#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface MBAimLine : NSObject

@property (nonatomic, assign) BOOL enabled;
/// Limites do campo em coordenadas normalizadas de tela (0.0 a 1.0) para calcular os quiques
@property (nonatomic, assign) CGRect normalizedArenaBounds;
/// Quantidade máxima de rebotes nas tabelas/paredes
@property (nonatomic, assign) NSInteger maxBounces;
/// Comprimento máximo da linha projetada em pontos de tela
@property (nonatomic, assign) CGFloat maxTrajectoryLength;

+ (instancetype)shared;
- (void)start;
- (void)stop;

@end

NS_ASSUME_NONNULL_END
