#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>

#define kDomain @"com.mimi.modelspoofer"
#define kNotifStr @"com.mimi.modelspoofer/reload"

@interface ModelSpooferRootListController : PSListController
@end

@implementation ModelSpooferRootListController

- (NSArray *)specifiers {
    if (_specifiers) return _specifiers;
    NSArray *models = @[
      @[@"iPhone 11",@"iPhone12,1"],@[@"iPhone 11 Pro",@"iPhone12,3"],@[@"iPhone 11 Pro Max",@"iPhone12,5"],
      @[@"iPhone SE 2",@"iPhone12,8"],
      @[@"iPhone 12 mini",@"iPhone13,1"],@[@"iPhone 12",@"iPhone13,2"],@[@"iPhone 12 Pro",@"iPhone13,3"],@[@"iPhone 12 Pro Max",@"iPhone13,4"],
      @[@"iPhone 13 mini",@"iPhone14,4"],@[@"iPhone 13",@"iPhone14,5"],@[@"iPhone 13 Pro",@"iPhone14,2"],@[@"iPhone 13 Pro Max",@"iPhone14,3"],
      @[@"iPhone SE 3",@"iPhone14,6"],
      @[@"iPhone 14",@"iPhone14,7"],@[@"iPhone 14 Plus",@"iPhone14,8"],@[@"iPhone 14 Pro",@"iPhone15,2"],@[@"iPhone 14 Pro Max",@"iPhone15,3"],
      @[@"iPhone 15",@"iPhone15,4"],@[@"iPhone 15 Plus",@"iPhone15,5"],@[@"iPhone 15 Pro",@"iPhone16,1"],@[@"iPhone 15 Pro Max",@"iPhone16,2"],
      @[@"iPhone 16",@"iPhone17,3"],@[@"iPhone 16 Plus",@"iPhone17,4"],@[@"iPhone 16 Pro",@"iPhone17,1"],@[@"iPhone 16 Pro Max",@"iPhone17,2"],
      @[@"iPhone 16e",@"iPhone17,5"],
      @[@"iPhone 17",@"iPhone18,3"],@[@"iPhone 17 Pro",@"iPhone18,1"],@[@"iPhone 17 Pro Max",@"iPhone18,2"],@[@"iPhone Air",@"iPhone18,4"],
      @[@"iPhone 18 Pro",@"iPhone19,1"],@[@"iPhone 18 Pro Max",@"iPhone19,2"],
    ];
    NSMutableArray *titles = [NSMutableArray array], *values = [NSMutableArray array];
    for (NSArray *m in models) { [titles addObject:m[0]]; [values addObject:m[1]]; }

    NSMutableArray *specs = [NSMutableArray array];
    [specs addObject:[PSSpecifier groupSpecifierWithName:@"Model Spoofer"]];

    PSSpecifier *sw = [PSSpecifier preferenceSpecifierNamed:@"Включить" target:self
        set:@selector(setPreferenceValue:specifier:) get:@selector(readPreferenceValue:)
        detail:nil cell:PSSwitchCell edit:nil];
    [sw setProperty:kDomain forKey:@"defaults"];
    [sw setProperty:@"enabled" forKey:@"key"];
    [sw setProperty:@YES forKey:@"default"];
    [sw setProperty:kNotifStr forKey:@"PostNotification"];
    [specs addObject:sw];

    PSSpecifier *model = [PSSpecifier preferenceSpecifierNamed:@"Модель" target:self
        set:@selector(setPreferenceValue:specifier:) get:@selector(readPreferenceValue:)
        detail:NSClassFromString(@"PSListItemsController") cell:PSLinkListCell edit:nil];
    [model setProperty:kDomain forKey:@"defaults"];
    [model setProperty:@"model" forKey:@"key"];
    [model setProperty:@"iPhone18,2" forKey:@"default"];
    [model performSelector:@selector(setValues:titles:) withObject:values withObject:titles];
    [model setProperty:kNotifStr forKey:@"PostNotification"];
    [specs addObject:model];

    [specs addObject:[PSSpecifier groupSpecifierWithName:@"Версия iOS (для приложений)"]];
    PSSpecifier *ver = [PSSpecifier preferenceSpecifierNamed:@"Версия" target:self
        set:@selector(setPreferenceValue:specifier:) get:@selector(readPreferenceValue:)
        detail:NSClassFromString(@"PSListItemsController") cell:PSLinkListCell edit:nil];
    [ver setProperty:kDomain forKey:@"defaults"];
    [ver setProperty:@"iosVersion" forKey:@"key"];
    [ver setProperty:@"real" forKey:@"default"];
    [ver performSelector:@selector(setValues:titles:)
              withObject:@[@"real",@"15.8",@"16.7",@"17.7",@"18.0",@"18.6",@"19.1",@"26.0"]
              withObject:@[@"Реальная",@"15.8",@"16.7",@"17.7",@"18.0",@"18.6",@"19.1",@"26.0"]];
    [ver setProperty:kNotifStr forKey:@"PostNotification"];
    [specs addObject:ver];

    _specifiers = specs;
    return _specifiers;
}
@end
