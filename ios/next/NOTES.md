# Next native build (build 3): haptics, no keyboard bar, Lock Screen countdown, widgets

The page side is live already (v133): it sends `haptic`, `live` and `widgets` messages only when the app says it can
(`window.NATIVE_FEATURES`), so today's build ignores them.

## At the Mac (user, in Xcode, ~5 min)
1. File > New > Target… > Widget Extension. Product name **ChecklistsWidgets**. Tick **Include Live Activity**;
   untick Include Control and Include Configuration App Intent. Finish; "Activate" the scheme or not, either is fine.
2. Target **Checklists** > Signing & Capabilities > + Capability > **App Groups** > + `group.com.danipuskas.checklists`.
   Same for target **ChecklistsWidgets** (tick the same group).

## Then me (bridge)
3. Commit Checklists/{FlightShared,Haptics,KeyboardBar,LiveFlight,WidgetData}.swift into ~/Documents/Checklists-iOS/Checklists/
   and ChecklistsWidgets/{ChecklistsWidgetsBundle,ChecklistsWidgets,ChecklistsWidgetsLiveActivity,FlightShared}.swift
   over the generated ones in ~/Documents/Checklists-iOS/ChecklistsWidgets/ (stage them first for expectedMtimeMs).
4. Copy web/index.html (current version) into ~/Documents/Checklists-iOS/web/.
5. Re-stage project.pbxproj (Xcode changed it), then run apply.py in device bash from the project folder.
   Check the widget target folder is a synchronized group (PBXFileSystemSynchronizedRootGroup) so FlightShared.swift is in.
6. Bump CURRENT_PROJECT_VERSION to 3 (app and widget targets).

## User
7. ▶ once on the iPhone to check it builds; then Any iOS Device > Product > Archive > Distribute App > App Store Connect.
8. TestFlight: add build 3 to the group, update on iPhone and iPad. Long-press the Home Screen > + > Checklists to add the
   widget; Lock Screen widget via Customize.
