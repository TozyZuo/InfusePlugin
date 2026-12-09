#import <Foundation/Foundation.h>
#import <objc/runtime.h>


static void WriteEvent(NSString *event) {
    static NSFileHandle *file;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:@"InfusePlugin.log"];
        [NSFileManager.defaultManager createFileAtPath:path contents:nil attributes:nil];
        file = [NSFileHandle fileHandleForWritingAtPath:path];
    });
    @synchronized (file) {
        [file writeData:[[event stringByAppendingString:@"\n"] dataUsingEncoding:NSUTF8StringEncoding] error:nil];
    }
}

static NSString *TrackSummary(id result) {
    if (![result isKindOfClass:NSArray.class]) {
        return result ? NSStringFromClass([result class]) : @"nil";
    }
    NSMutableArray *tracks = [NSMutableArray array];
    for (id track in (NSArray *)result) {
        NSMutableDictionary *fields = [NSMutableDictionary dictionary];
        for (NSString *key in @[@"streamIndex", @"streamId", @"codecId", @"language"]) {
            @try {
                id value = [track valueForKey:key];
                if ([value isKindOfClass:NSNumber.class] || [value isKindOfClass:NSString.class]) {
                    fields[key] = value;
                }
            } @catch (__unused NSException *exception) {
            }
        }
        [tracks addObject:fields];
    }
    return tracks.description;
}

static Method DeclaredMethod(Class cls, SEL selector) {
    unsigned int count = 0;
    Method *methods = class_copyMethodList(cls, &count);
    Method result = NULL;
    for (unsigned int i = 0; i < count; i++) {
        if (method_getName(methods[i]) == selector) {
            result = methods[i];
            break;
        }
    }
    free(methods);
    return result;
}

static char MethodType(Method method, unsigned int index, BOOL isReturnType) {
    char type[8] = {0};
    if (isReturnType) {
        method_getReturnType(method, type, sizeof(type));
    } else {
        method_getArgumentType(method, index, type, sizeof(type));
    }
    return type[0];
}

static void HookRegistration(Class cls, const char *name, BOOL isTrackList) {
    SEL selector = sel_registerName(name);
    Method method = DeclaredMethod(cls, selector);
    if (!method) return;
    NSString *label = [NSString stringWithFormat:@"%@.%s", NSStringFromClass(cls), name];
    WriteEvent([NSString stringWithFormat:@"Registration %@ %s", label, method_getTypeEncoding(method)]);
    if (method_getNumberOfArguments(method) != 3 ||
        MethodType(method, 0, YES) != 'v' || MethodType(method, 2, NO) != '@') return;

    void (*original)(id, SEL, id) = (void *)method_getImplementation(method);
    IMP replacement = imp_implementationWithBlock(^(id receiver, id argument) {
        NSString *summary = isTrackList ? TrackSummary(argument)
            : (argument ? NSStringFromClass(object_getClass(argument)) : @"nil");
        if (selector == sel_registerName("setStreamAttributes:") &&
            [argument isKindOfClass:NSDictionary.class]) {
            NSMutableArray *ids = [NSMutableArray array];
            for (id key in (NSDictionary *)argument) {
                if ([key isKindOfClass:NSNumber.class]) [ids addObject:key];
            }
            summary = [[ids sortedArrayUsingSelector:@selector(compare:)] description];
        }
        WriteEvent([NSString stringWithFormat:@"%@ %@ %@", NSDate.date, label, summary]);
        original(receiver, selector, argument);
    });
    method_setImplementation(method, replacement);
}

static void HookTrackGetter(Class cls, SEL selector) {
    Method method = DeclaredMethod(cls, selector);
    if (!method || method_getNumberOfArguments(method) != 2 ||
        MethodType(method, 0, YES) != '@') return;

    id (*original)(id, SEL) = (void *)method_getImplementation(method);
    NSMutableDictionary *lastSeen = [NSMutableDictionary dictionary];
    NSString *label = [NSString stringWithFormat:@"%@.%@", NSStringFromClass(cls), NSStringFromSelector(selector)];
    IMP replacement = imp_implementationWithBlock(^id(id receiver) {
        id result = original(receiver, selector);
        NSString *summary = TrackSummary(result);
        NSValue *key = [NSValue valueWithNonretainedObject:receiver];
        @synchronized (lastSeen) {
            if (![lastSeen[key] isEqual:summary]) {
                if (lastSeen.count >= 64) [lastSeen removeAllObjects];
                lastSeen[key] = summary;
                WriteEvent([NSString stringWithFormat:@"%@ %@ %@", NSDate.date, label, summary]);
            }
        }
        return result;
    });
    method_setImplementation(method, replacement);
    WriteEvent([@"Hooked " stringByAppendingString:label]);
}

static void HookBlurayParsing(void) {
    Class cls = objc_getClass("FCBlurayMovie");
    SEL selector = sel_registerName("parseStreamsWithTitle:");
    Method method = DeclaredMethod(cls, selector);
    if (!method || method_getNumberOfArguments(method) != 3 ||
        MethodType(method, 0, YES) != '@' || MethodType(method, 2, NO) != '^') return;
    id (*original)(id, SEL, const void *) = (void *)method_getImplementation(method);
    method_setImplementation(method, imp_implementationWithBlock(^id(id receiver, const void *title) {
        id result = original(receiver, selector, title);
        NSString *summary = TrackSummary(result);
        if ([result isKindOfClass:NSDictionary.class]) {
            NSMutableDictionary *groups = [NSMutableDictionary dictionary];
            [(NSDictionary *)result enumerateKeysAndObjectsUsingBlock:^(id key, id value, __unused BOOL *stop) {
                if ([key isKindOfClass:NSNumber.class]) groups[key] = TrackSummary(value);
            }];
            summary = groups.description;
        }
        WriteEvent([NSString stringWithFormat:@"%@ Bluray title parser %@", NSDate.date, summary]);
        return result;
    }));
}

static void HookProbeLimit(void) {
    Class cls = objc_getClass("FCFFMPEGDemuxingStream");
    Class bluray = objc_getClass("FCBlurayDemuxingStream");
    SEL selector = sel_registerName("performOpenOperationWithProbesizeLimit:");
    Method method = DeclaredMethod(cls, selector);
    if (!bluray || !method || method_getNumberOfArguments(method) != 3 ||
        MethodType(method, 0, YES) != 'v' || MethodType(method, 2, NO) != 'q') return;

    void (*original)(id, SEL, int64_t) = (void *)method_getImplementation(method);
    method_setImplementation(method, imp_implementationWithBlock(^(id receiver, int64_t limit) {
        if ([receiver isKindOfClass:bluray]) {
            int64_t originalLimit = limit;
            WriteEvent([NSString stringWithFormat:@"%@ %@ probe limit %lld -> %lld", NSDate.date,
                        NSStringFromClass(object_getClass(receiver)), (long long)originalLimit,
                        (long long)limit]);
        }
        original(receiver, selector, limit);
    }));
}

static NSArray *Descriptors(id receiver, const char *name) {
    SEL selector = sel_registerName(name);
    Method method = class_getInstanceMethod(object_getClass(receiver), selector);
    if (!method || method_getNumberOfArguments(method) != 2 || MethodType(method, 0, YES) != '@') return nil;
    id (*getter)(id, SEL) = (void *)method_getImplementation(method);
    id value = getter(receiver, selector);
    return [value isKindOfClass:NSArray.class] ? value : nil;
}

static BOOL HasStreamIndex(NSArray *descriptors, int32_t index) {
    for (id descriptor in descriptors) {
        @try {
            id value = [descriptor valueForKey:@"streamIndex"];
            if ([value isKindOfClass:NSNumber.class] && [value intValue] == index) return YES;
        } @catch (__unused NSException *exception) {
        }
    }
    return NO;
}

static void RefreshForNewPacket(id receiver, int32_t index) {
    if (index < 2) return;
    NSArray *audio = Descriptors(receiver, "audioStreamDescriptors");
    NSArray *subtitles = Descriptors(receiver, "subtitleStreamDescriptors");
    if (!audio.count || HasStreamIndex(audio, index) || HasStreamIndex(subtitles, index) ||
        HasStreamIndex(Descriptors(receiver, "videoStreamDescriptors"), index)) return;

    SEL selector = sel_registerName("prepareStreamsDescriptors");
    Method method = class_getInstanceMethod(object_getClass(receiver), selector);
    if (!method || method_getNumberOfArguments(method) != 2 || MethodType(method, 0, YES) != 'v') {
        WriteEvent(@"Refresh skipped: unsupported prepareStreamsDescriptors signature");
        return;
    }
    WriteEvent([NSString stringWithFormat:@"%@ Refresh before stream=%d audio=%@ subtitles=%@",
                NSDate.date, index, TrackSummary(audio), TrackSummary(subtitles)]);
    void (*prepare)(id, SEL) = (void *)method_getImplementation(method);
    prepare(receiver, selector);
    WriteEvent([NSString stringWithFormat:@"%@ Refresh after stream=%d audio=%@ subtitles=%@",
                NSDate.date, index, TrackSummary(Descriptors(receiver, "audioStreamDescriptors")),
                TrackSummary(Descriptors(receiver, "subtitleStreamDescriptors"))]);
}

// Offsets belong to the exact arm64 type encoding checked below.
static void HookBlurayPackets(void) {
    Class cls = objc_getClass("FCBlurayDemuxingStream");
    SEL selector = sel_registerName("internalReadPacket:");
    Method method = DeclaredMethod(cls, selector);
    const char *expected = "q24@0:8^{?=qBB{AVPacket=^{AVBufferRef}qq*iii^{AVPacketSideData}iqq^v^{AVBufferRef}{AVRational=ii}}@}16";
    if (!method || strcmp(method_getTypeEncoding(method), expected) != 0) return;

    int64_t (*original)(id, SEL, void *) = (void *)method_getImplementation(method);
    NSMutableSet *seen = [NSMutableSet set];
    method_setImplementation(method, imp_implementationWithBlock(^int64_t(id receiver, void *output) {
        int64_t result = original(receiver, selector, output);
        if (!output) return result;
        int32_t size, streamIndex;
        memcpy(&size, (const char *)output + 48, sizeof(size));
        memcpy(&streamIndex, (const char *)output + 52, sizeof(streamIndex));
        if (size > 0 && size <= 16 * 1024 * 1024 && streamIndex >= 0 && streamIndex <= 64) {
            NSString *key = [NSString stringWithFormat:@"%p:%d:%lld", receiver, streamIndex, (long long)result];
            BOOL first = NO;
            @synchronized (seen) {
                if (seen.count < 128 && ![seen containsObject:key]) {
                    [seen addObject:key];
                    first = YES;
                    WriteEvent([NSString stringWithFormat:@"%@ Bluray packet stream=%d size=%d status=%lld",
                                NSDate.date, streamIndex, size, (long long)result]);
                }
            }
            if (first && result == 0) RefreshForNewPacket(receiver, streamIndex);
        }
        return result;
    }));
    WriteEvent(@"Hooked FCBlurayDemuxingStream.internalReadPacket:");
}

__attribute__((constructor))
static void StartDiagnostics(void) {
    @autoreleasepool {
        if (![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.firecore.infuse"]) return;
        WriteEvent(@"InfusePlugin 1.0 started");
        unsigned int count = 0;
        Class *classes = objc_copyClassList(&count);
        for (unsigned int index = 0; index < count; index++) {
            Class cls = classes[index];
            if (strncmp(class_getName(cls), "FC", 2) != 0) continue;
            HookTrackGetter(cls, sel_registerName("audioStreamDescriptors"));
            HookTrackGetter(cls, sel_registerName("subtitleStreamDescriptors"));
            HookRegistration(cls, "setAudioStreamDescriptors:", YES);
            HookRegistration(cls, "setSubtitlesStreamDescriptors:", YES);
            HookRegistration(cls, "parseStreamsWithTitle:", NO);
            HookRegistration(cls, "setStreamAttributes:", NO);
            HookRegistration(cls, "addStreamDescriptorWithCodecName:", NO);
            const char *className = class_getName(cls);
            if (strstr(className, "Demux") || strncmp(className, "FCBluray", 8) == 0 ||
                strcmp(className, "FCFFMPEGDemuxingStream") == 0) {
                const char *probes[] = {"openWithProbesizeLimit:", "performOpenOperationWithProbesizeLimit:",
                                        "reopenWithProbesizeLimit:", "setClipInfoArrays:", "internalReadPacket:",
                                        "readPacketToBuffer", "streamDescriptorsForType:", "setupStream",
                                        "setupStreamIfNeeded", "setCurrentStreamDescriptor:forType:"};
                for (unsigned int j = 0; j < sizeof(probes) / sizeof(probes[0]); j++) {
                    Method method = DeclaredMethod(cls, sel_registerName(probes[j]));
                    if (method) WriteEvent([NSString stringWithFormat:@"Probe %s.%s %s",
                                            className, probes[j], method_getTypeEncoding(method)]);
                }
            }
        }
        free(classes);
        HookBlurayParsing();
        HookProbeLimit();
        HookBlurayPackets();
    }
}
