#import <Foundation/Foundation.h>
#import <Cordova/CDVPlugin.h>
#import <Cordova/CDVPluginResult.h>
#import "SecureStorage.h"

// Oksigenia Aty: the keychain items live in the access group of the app group named by AtyKeychainGroup in Info.plist.
// Unlike the app's own group (its App ID, prefixed by the team that signs it), an app group does not change when the app
// is transferred to another developer account, so the items survive the transfer. On start, the items left in the app's
// own group are moved there; new ones are added there. A build without the key, or without the entitlement, keeps the
// app's own group, as before.
static NSDictionary* atyLastMove = nil;

@implementation SecureStorage

- (void)pluginInitialize {
    atyLastMove = [SecureStorage moveItemsToKeychainGroup];
    NSLog(@"SecureStorage: keychain group %@, moved %@", [SecureStorage keychainGroup], atyLastMove);
}

/** The app group whose access group keeps the items, or nil when the build has none. */
+ (NSString*)keychainGroup {
    id group = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"AtyKeychainGroup"];

    return ([group isKindOfClass:[NSString class]] && [group length] > 0) ? group : nil;
}

/** The attributes of the generic passwords the app can read without asking the user, or an empty list. */
+ (NSArray*)keychainItems {
    NSDictionary* query = @{
        (id)kSecClass: (id)kSecClassGenericPassword,
        (id)kSecMatchLimit: (id)kSecMatchLimitAll,
        (id)kSecReturnAttributes: @YES,
        // Items behind Face ID or Touch ID are left out rather than prompting; the fingerprint plugin moves its own.
        (id)kSecUseAuthenticationUI: (id)kSecUseAuthenticationUISkip,
    };
    CFTypeRef result = NULL;

    OSStatus status = SecItemCopyMatching((CFDictionaryRef)query, &result);
    if (status != errSecSuccess || result == NULL) {
        if (status != errSecItemNotFound) {
            NSLog(@"SecureStorage: cannot list the keychain. Status: %d", (int) status);
        }

        return @[];
    }

    NSArray* items = (__bridge_transfer NSArray*)result;

    return [items isKindOfClass:[NSArray class]] ? items : @[];
}

/** The query that finds one item of the list in its current access group. */
+ (NSMutableDictionary*)queryForItem:(NSDictionary*)item {
    NSMutableDictionary* query = [NSMutableDictionary new];
    query[(id)kSecClass] = (id)kSecClassGenericPassword;
    query[(id)kSecAttrAccessGroup] = item[(id)kSecAttrAccessGroup];
    // Never a prompt on start: an item that needs the user fails instead and stays where it is.
    query[(id)kSecUseAuthenticationUI] = (id)kSecUseAuthenticationUIFail;
    if (item[(id)kSecAttrAccount] != nil) {
        query[(id)kSecAttrAccount] = item[(id)kSecAttrAccount];
    }
    if (item[(id)kSecAttrService] != nil) {
        query[(id)kSecAttrService] = item[(id)kSecAttrService];
    }

    return query;
}

/**
 * Moves the items outside the app group's access group into it: by changing their group in place or, if the keychain
 * refuses that, by copying them there and deleting the original. Returns how many were moved, copied and left behind.
 */
+ (NSDictionary*)moveItemsToKeychainGroup {
    NSString* group = [SecureStorage keychainGroup];
    int moved = 0, copied = 0, failed = 0;

    if (group == nil) {
        return @{@"moved": @0, @"copied": @0, @"failed": @0};
    }

    for (NSDictionary* item in [SecureStorage keychainItems]) {
        NSString* itemGroup = item[(id)kSecAttrAccessGroup];
        if (itemGroup == nil || [itemGroup isEqualToString:group] ||
                [item[(id)kSecAttrAccount] isEqual:@"__aio_key"]) {
            // The PIN behind Face ID or Touch ID moves the next time the user unlocks it (the fingerprint plugin's patch).
            continue;
        }

        NSMutableDictionary* query = [SecureStorage queryForItem:item];
        OSStatus status = SecItemUpdate((CFDictionaryRef)query, (CFDictionaryRef)@{(id)kSecAttrAccessGroup: group});

        if (status == errSecSuccess) {
            moved++;
            continue;
        }
        if (status == errSecMissingEntitlement) {
            // A build signed without the app group: nothing can go there. Leave everything as it is.
            NSLog(@"SecureStorage: the app cannot use the keychain group %@", group);
            failed++;
            break;
        }

        // Copy it into the group and delete the original. An item already there (a copy whose original could not be
        // deleted last time) wins: it is the one the app has been reading.
        query[(id)kSecReturnData] = @YES;
        query[(id)kSecMatchLimit] = (id)kSecMatchLimitOne;
        CFTypeRef data = NULL;
        status = SecItemCopyMatching((CFDictionaryRef)query, &data);
        [query removeObjectForKey:(id)kSecReturnData];
        [query removeObjectForKey:(id)kSecMatchLimit];

        if (status != errSecSuccess || data == NULL) {
            NSLog(@"SecureStorage: cannot read the item %@ to move it. Status: %d", item[(id)kSecAttrAccount], (int) status);
            failed++;
            continue;
        }

        NSMutableDictionary* copy = [NSMutableDictionary new];
        copy[(id)kSecClass] = (id)kSecClassGenericPassword;
        copy[(id)kSecAttrAccessGroup] = group;
        copy[(id)kSecAttrAccessible] = item[(id)kSecAttrAccessible] ?: (id)kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly;
        copy[(id)kSecValueData] = (__bridge_transfer NSData*)data;
        if (item[(id)kSecAttrAccount] != nil) {
            copy[(id)kSecAttrAccount] = item[(id)kSecAttrAccount];
        }
        if (item[(id)kSecAttrService] != nil) {
            copy[(id)kSecAttrService] = item[(id)kSecAttrService];
        }

        status = SecItemAdd((CFDictionaryRef)copy, nil);
        if (status != errSecSuccess && status != errSecDuplicateItem) {
            NSLog(@"SecureStorage: cannot copy the item %@ to the group. Status: %d", item[(id)kSecAttrAccount], (int) status);
            failed++;
            continue;
        }

        [query removeObjectForKey:(id)kSecUseAuthenticationUI];
        SecItemDelete((CFDictionaryRef)query);
        copied++;
    }

    return @{@"moved": @(moved), @"copied": @(copied), @"failed": @(failed)};
}

/** Where the keychain items are: the group, how many are in it and outside it, and what the last start moved. */
- (void)keychainStatus:(CDVInvokedUrlCommand*)command {
    NSString* group = [SecureStorage keychainGroup];
    int inGroup = 0, outside = 0;

    for (NSDictionary* item in [SecureStorage keychainItems]) {
        if (group != nil && [item[(id)kSecAttrAccessGroup] isEqualToString:group]) {
            inGroup++;
        } else {
            outside++;
        }
    }

    NSDictionary* result = @{
        @"group": group ?: @"",
        @"inGroup": @(inGroup),
        @"outside": @(outside),
        @"lastMove": atyLastMove ?: @{},
    };
    CDVPluginResult* pluginResult = [CDVPluginResult resultWithStatus:CDVCommandStatus_OK messageAsDictionary:result];
    [self.commandDelegate sendPluginResult:pluginResult callbackId:command.callbackId];
}

- (void)get:(CDVInvokedUrlCommand*)command {
    NSArray* names = [command argumentAtIndex:0];
    NSString* collection = [command argumentAtIndex:1 withDefault:@""];
    NSMutableDictionary* result = [NSMutableDictionary new];

    NSLog(@"SecureStorage: Get values with names %@ in collection %@", names, collection);

    for (NSString* name in names) {
        NSString* value = [self getValue:name inCollection:collection];
        if (value != nil) {
            result[name] = value;
        }
    }

    CDVPluginResult* pluginResult = [CDVPluginResult resultWithStatus:CDVCommandStatus_OK messageAsDictionary:result];
    [self.commandDelegate sendPluginResult:pluginResult callbackId:command.callbackId];
}

- (NSString *)getValue:(NSString*)name inCollection:(NSString*)collection {
    if ([name length] == 0) {
        return nil;
    }

    NSDictionary* query = @{
        (id)kSecClass: (id)kSecClassGenericPassword,
        (id)kSecAttrAccount: name,
        (id)kSecAttrService: collection,
        (id)kSecReturnData: @YES,
        (id)kSecMatchLimit: (id)kSecMatchLimitOne
    };
    NSData* storedData = NULL;

    OSStatus status = SecItemCopyMatching((CFDictionaryRef)query, (void *) &storedData);

    if (status == errSecSuccess) {
        return [[NSString alloc] initWithData:storedData encoding:NSUTF8StringEncoding];
    } else if (status != errSecItemNotFound) {
        NSLog(@"Error getting value for %@ in collection %@. Status: %d", name, collection, (int) status);
    }

    return nil;
}

- (void)store:(CDVInvokedUrlCommand*)command {

    NSDictionary* data = [command argumentAtIndex:0];
    NSString* collection = [command argumentAtIndex:1 withDefault:@""];
    NSArray* names = [data allKeys];
    BOOL error = false;

    // Variables to be able to rollback changes if something fails.
    NSMutableArray* insertedNames = [NSMutableArray new];
    NSMutableDictionary* previousValues = [NSMutableDictionary new];

    NSLog(@"SecureStorage: Store values with names %@ in collection %@", names, collection);

    for (NSString* name in data) {
        OSStatus status;
        NSString* storedValue = [self getValue:name inCollection:collection];

        if (storedValue != nil) {
            status = [self updateName:name withValue:data[name] inCollection: collection];
        } else {
            status = [self addName:name withValue:data[name] inCollection: collection];
        }

        if (status != errSecSuccess) {
            NSLog(@"Error storing value for %@ in collection %@. Status: %d", name, collection, (int) status);
            error = true;

            // Rollback.
            for (NSString *name in insertedNames) {
                [self deleteName:name fromCollection:collection];
            }
            for(NSString *name in previousValues) {
                [self updateName:name withValue:previousValues[name] inCollection: collection];
            }

            break;
        } else if (storedValue != nil) {
            previousValues[name] = storedValue;
        } else {
            [insertedNames addObject:name];
        }
    }

    CDVPluginResult* pluginResult;
    if (error) {
        pluginResult = [CDVPluginResult resultWithStatus:CDVCommandStatus_ERROR
            messageAsString:@"Error storing one or more values in secure storage."];
    } else {
        pluginResult = [CDVPluginResult resultWithStatus:CDVCommandStatus_OK];
    }

    [self.commandDelegate sendPluginResult:pluginResult callbackId:command.callbackId];
}

- (OSStatus)addName:(NSString*)name withValue:(NSString*)value inCollection:(NSString*)collection {
    NSData* newValue = [value dataUsingEncoding:NSUTF8StringEncoding];
    NSMutableDictionary* query = [NSMutableDictionary new];
    query[(id)kSecClass] = (id)kSecClassGenericPassword;
    query[(id)kSecAttrAccount] = name;
    query[(id)kSecAttrService] = collection;
    query[(id)kSecAttrAccessible] = (id)kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly;
    query[(id)kSecValueData] = newValue;

    // Oksigenia Aty: into the app group's access group, or the app's own if the build cannot use it.
    NSString* group = [SecureStorage keychainGroup];
    if (group != nil) {
        query[(id)kSecAttrAccessGroup] = group;
        OSStatus status = SecItemAdd((CFDictionaryRef)query, nil);
        if (status != errSecMissingEntitlement) {
            return status;
        }
        [query removeObjectForKey:(id)kSecAttrAccessGroup];
    }

    return SecItemAdd((CFDictionaryRef)query, nil);
}

- (OSStatus)updateName:(NSString*)name withValue:(NSString*)value inCollection:(NSString*)collection {
    NSData* newValue = [value dataUsingEncoding:NSUTF8StringEncoding];
    NSMutableDictionary* query = [NSMutableDictionary new];
    query[(id)kSecClass] = (id)kSecClassGenericPassword;
    query[(id)kSecAttrAccount] = name;
    query[(id)kSecAttrService] = collection;
    query[(id)kSecAttrAccessible] = (id)kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly;

    return SecItemUpdate((CFDictionaryRef)query, (CFDictionaryRef)@{
        (id)kSecValueData: newValue
    });
}

- (void)delete:(CDVInvokedUrlCommand*)command {
    NSArray* names = [command argumentAtIndex:0];
    NSString* collection = [command argumentAtIndex:1 withDefault:@""];
    BOOL error = false;

    // Variable to be able to rollback changes if something fails.
    NSMutableDictionary* deletedValues = [NSMutableDictionary new];

    NSLog(@"SecureStorage: Delete values with names %@ in collection %@", names, collection);

    for (NSString* name in names) {
        if ([name length] == 0) {
            continue;
        }

        NSString* storedValue = [self getValue:name inCollection:collection];
        if (storedValue == nil) {
            continue;
        }

        OSStatus status = [self deleteName:name fromCollection:collection];

        if (status != errSecSuccess && status != errSecItemNotFound) {
            NSLog(@"Error deleting entry with name %@ in collection %@. Status: %d", name, collection, (int) status);
            error = true;

            // Rollback.
            for (NSString *name in deletedValues) {
                [self addName:name withValue:deletedValues[name] inCollection:collection];
            }
        } else {
            deletedValues[name] = storedValue;
        }
    }

    CDVPluginResult* pluginResult;
    if (error) {
        pluginResult = [CDVPluginResult resultWithStatus:CDVCommandStatus_ERROR
            messageAsString:@"Error deleting one or more values from secure storage."];
    } else {
        pluginResult = [CDVPluginResult resultWithStatus:CDVCommandStatus_OK];
    }

    [self.commandDelegate sendPluginResult:pluginResult callbackId:command.callbackId];
}

- (OSStatus)deleteName:(NSString*)name fromCollection:(NSString*)collection {
    NSDictionary* query = @{
        (id)kSecClass: (id)kSecClassGenericPassword,
        (id)kSecAttrAccount: name,
        (id)kSecAttrService: collection,
    };

    return SecItemDelete((CFDictionaryRef)query);
}

- (void)deleteCollection:(CDVInvokedUrlCommand*)command {
    NSString* collection = [command argumentAtIndex:0 withDefault:@""];

    if ([collection length] == 0) {
        NSLog(@"SecureStorage: Collection cannot be empty in deleteCollection");
        CDVPluginResult* pluginResult = [CDVPluginResult resultWithStatus:CDVCommandStatus_OK];
        [self.commandDelegate sendPluginResult:pluginResult callbackId:command.callbackId];

        return;
    }

    NSLog(@"SecureStorage: Delete all values in collection %@", collection);

    NSDictionary* query = @{
        (id)kSecClass: (id)kSecClassGenericPassword,
        (id)kSecAttrService: collection,
    };

    OSStatus status = SecItemDelete((CFDictionaryRef)query);

    CDVPluginResult* pluginResult;
    if (status == errSecSuccess || status == errSecItemNotFound) {
        pluginResult = [CDVPluginResult resultWithStatus:CDVCommandStatus_OK];
    } else {
        NSLog(@"Error deleting all values in collection %@. Status: %d", collection, (int) status);
        pluginResult = [CDVPluginResult resultWithStatus:CDVCommandStatus_IO_EXCEPTION
            messageAsString:@"Error deleting values from secure storage."];
    }

    [self.commandDelegate sendPluginResult:pluginResult callbackId:command.callbackId];
}

@end
