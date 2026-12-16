// Version-independent Keychain client. Only a verified release of our parent
// app can use it. No item identifiers, paths or secrets are accepted as options.
#import <Foundation/Foundation.h>
#import <Security/Security.h>
#include <sys/stat.h>
#include <unistd.h>

static BOOL trustedParent(void) {
    pid_t pid = getppid();
    struct stat in, out;
    if (pid <= 1 || fstat(STDIN_FILENO, &in) || fstat(STDOUT_FILENO, &out) ||
        !S_ISFIFO(in.st_mode) || !S_ISFIFO(out.st_mode)) return NO;
    SecCodeRef parent = NULL;
    SecRequirementRef requirement = NULL;
    NSDictionary *attributes = @{(__bridge id)kSecGuestAttributePid: @(pid)};
    OSStatus status = SecCodeCopyGuestWithAttributes(NULL, (__bridge CFDictionaryRef)attributes,
                                                     kSecCSDefaultFlags, &parent);
    if (!status) status = SecRequirementCreateWithString(CFSTR(PARENT_REQUIREMENT),
                                                        kSecCSDefaultFlags, &requirement);
    if (!status) status = SecCodeCheckValidity(parent, kSecCSStrictValidate, requirement);
    if (requirement) CFRelease(requirement);
    if (parent) CFRelease(parent);
    return !status && getppid() == pid;
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        if (argc != 2 || !trustedParent()) return 3;
        NSString *action = @(argv[1]);
        if ([action isEqual:@"check"]) return 0;
        BOOL interactive = [action isEqual:@"authorize"];
        // The login keychain is file-based. Disable UI in this short-lived
        // process only, including during token renewal, sign-out and updates.
        if (!interactive && SecKeychainSetUserInteractionAllowed(false)) return 3;
        NSMutableDictionary *query = [@{
            (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
            (__bridge id)kSecAttrService: @"io.github.micro23.micro-pandora",
            (__bridge id)kSecAttrAccount: @"pandora-direct"
        } mutableCopy];
        OSStatus status;
        if (interactive || [action isEqual:@"lookup"]) {
            query[(__bridge id)kSecReturnData] = @YES;
            CFTypeRef result = NULL;
            status = SecItemCopyMatching((__bridge CFDictionaryRef)query, &result);
            NSData *data = CFBridgingRelease(result);
            if (status == errSecItemNotFound) return 1;
            if (!status) {
                if (!data.length || data.length > 8191) return 3;
                [NSFileHandle.fileHandleWithStandardOutput writeData:data];
            }
        } else if ([action isEqual:@"store"]) {
            NSData *data = [NSFileHandle.fileHandleWithStandardInput readDataToEndOfFile];
            if (!data.length || data.length > 8191) return 3;
            NSDictionary *change = @{(__bridge id)kSecValueData: data};
            status = SecItemUpdate((__bridge CFDictionaryRef)query, (__bridge CFDictionaryRef)change);
            if (status == errSecItemNotFound) {
                [query addEntriesFromDictionary:change];
                status = SecItemAdd((__bridge CFDictionaryRef)query, NULL);
            }
        } else if ([action isEqual:@"clear"]) {
            status = SecItemDelete((__bridge CFDictionaryRef)query);
        } else return 3;
        if (status == errSecInteractionNotAllowed || status == errSecAuthFailed ||
            status == errSecUserCanceled || status == errSecInteractionRequired) return 2;
        return status ? 3 : 0;
    }
}
