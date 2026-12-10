# Run on the Mac (device bash) from ~/mnt/Documents/Checklists-iOS AFTER:
#  1. the ChecklistsWidgets target exists (File > New > Target > Widget Extension, "Include Live Activity"),
#  2. App Groups (group.com.danipuskas.checklists) is on for both targets,
#  3. the new .swift files are copied into Checklists/ and ChecklistsWidgets/.
# It wires the app side: the messages from the page, the keyboard bar, Live Activities in Info.plist, the new app files
# in the project, and the widget target's settings (iOS 17, no main-actor default).
import re, random, sys
def rep(s, a, b, n=1):
    if s.count(a) != n: sys.exit('not found once: ' + a[:70])
    return s.replace(a, b)
def uid(): return ''.join(random.choice('0123456789ABCDEF') for _ in range(24))

W = 'Checklists/WebViewController.swift'; w = open(W).read()
if 'NATIVE_FEATURES' not in w:
    w = rep(w, 'source: "window.NATIVE_APP=true;', 'source: "window.NATIVE_APP=true;window.NATIVE_FEATURES={live:true,widgets:true,haptics:true,nobar:true};')
    w = rep(w, '        hideEdgeBlur(wv.scrollView)\n', '        hideEdgeBlur(wv.scrollView)\n        wv.hideFormAccessoryBar()                     // no ‹ › Done bar above the keyboard\n        wv.scrollView.keyboardDismissMode = .interactive // drag down to put the keyboard away\n')
    w = rep(w, '        case "theme":', '''        case "haptic":
            Haptics.play(body["kind"] as? String ?? "light")
        case "live":
            if #available(iOS 16.2, *) {
                LiveFlight.update(route: body["route"] as? String ?? "", items: body["items"] as? [[String: Any]] ?? [])
            }
        case "widgets":
            WidgetData.save(body["trips"] as? [[String: Any]] ?? [])
        case "theme":''')
    open(W, 'w').write(w)

I = 'Checklists/Info.plist'; p = open(I).read()
if 'NSSupportsLiveActivities' not in p:
    p = rep(p, '\t<key>NSAlarmKitUsageDescription</key>', '\t<key>NSSupportsLiveActivities</key>\n\t<true/>\n\t<key>NSAlarmKitUsageDescription</key>')
    open(I, 'w').write(p)

P = 'Checklists.xcodeproj/project.pbxproj'; s = open(P).read()
for name in ['FlightShared.swift', 'Haptics.swift', 'KeyboardBar.swift', 'LiveFlight.swift', 'WidgetData.swift']:
    if ('/* %s in Sources */' % name) in s and ('path = %s;' % name) in s: continue
    b, f = uid(), uid()
    s = rep(s, '/* Begin PBXBuildFile section */\n', '/* Begin PBXBuildFile section */\n\t\t%s /* %s in Sources */ = {isa = PBXBuildFile; fileRef = %s /* %s */; };\n' % (b, name, f, name))
    s = rep(s, '/* Begin PBXFileReference section */\n', '/* Begin PBXFileReference section */\n\t\t%s /* %s */ = {isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = %s; sourceTree = "<group>"; };\n' % (f, name, name))
    s = rep(s, '\t\t\t\tB2C3D4E5F60718293A4B5C6D /* Alarms.swift */,\n', '\t\t\t\tB2C3D4E5F60718293A4B5C6D /* Alarms.swift */,\n\t\t\t\t%s /* %s */,\n' % (f, name))
    s = rep(s, '\t\t\t\tA1B2C3D4E5F60718293A4B5C /* Alarms.swift in Sources */,\n', '\t\t\t\tA1B2C3D4E5F60718293A4B5C /* Alarms.swift in Sources */,\n\t\t\t\t%s /* %s in Sources */,\n' % (b, name))
# the widget target: runs from iOS 17 like the app, and without Xcode 26's main-actor default (WidgetKit calls it off the main thread)
def fix(block):
    if 'ChecklistsWidgets' not in block: return block
    block = re.sub(r'IPHONEOS_DEPLOYMENT_TARGET = [0-9.]+;', 'IPHONEOS_DEPLOYMENT_TARGET = 17.0;', block)
    if 'SWIFT_DEFAULT_ACTOR_ISOLATION' in block:
        block = re.sub(r'SWIFT_DEFAULT_ACTOR_ISOLATION = \w+;', 'SWIFT_DEFAULT_ACTOR_ISOLATION = nonisolated;', block)
    return block
s = re.sub(r'(isa = XCBuildConfiguration;.*?name = \w+;\n\t\t\};)', lambda m: fix(m.group(1)), s, flags=re.S)
open(P, 'w').write(s)
print('ok')
