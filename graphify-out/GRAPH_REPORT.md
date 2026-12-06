# Graph Report - yoopa  (2026-12-06)

## Corpus Check
- 43 files · ~25,140 words
- Verdict: corpus is large enough that graph structure adds value.
- Unclassified: 13 file(s) not represented in the graph (top: .plist 5, .entitlements 3, (none) 1)

## Summary
- 711 nodes · 1603 edges · 33 communities (27 shown, 6 thin omitted)
- Extraction: 91% EXTRACTED · 9% INFERRED · 0% AMBIGUOUS · INFERRED: 152 edges (avg confidence: 0.85)
- Token cost: 0 input · 0 output

## Graph Freshness
- Built from commit: `6ab9c148`
- Run `git rev-parse HEAD` and compare to check if the graph is stale.
- Run `graphify update .` after code changes (no API cost).

## Community Hubs (Navigation)
- YoopaEvent
- HangoutProfileSettings
- FriendsManager
- ProximityMonitor
- View
- ProximityRuntime
- BlockingBreak
- Color
- LiveHangoutScreen
- ShapeStyle
- AvatarView
- HangoutBubble
- Events.swift
- ContentState
- YoopaActivity
- HangoutCard
- MainShell
- index.js
- Font
- LocationUploadManager
- ContentView
- AGENTS.md
- README.md
- FriendsError
- PlaceholderData.swift
- BackgroundWork
- ProfileScreen
- BlockingBreak.swift
- HomeScreen
- AuthenticationView
- IconTile
- .short
- .body

## God Nodes (most connected - your core abstractions)
1. `ProximityMonitor` - 55 edges
2. `LocationUploadManager` - 36 edges
3. `YoopaEvent` - 34 edges
4. `MainShell` - 34 edges
5. `FriendsManager` - 34 edges
6. `ProximityRuntime` - 28 edges
7. `EventsManager` - 26 edges
8. `CreateEventSheet` - 24 edges
9. `ShapeStyle` - 23 edges
10. `LiveHangoutScreen` - 22 edges

## Surprising Connections (you probably didn't know these)
- `.hours` --references--> `HangoutRecord`  [INFERRED]
  yoopa/Screens/ProfileScreen.swift → yoopa/ProximityMonitor.swift
- `.hangoutCard` --references--> `ProximityMonitor`  [INFERRED]
  yoopa/Screens/MainShell.swift → yoopa/ProximityMonitor.swift
- `.friendPins` --references--> `FriendsManager`  [INFERRED]
  yoopa/Screens/MainShell.swift → yoopa/Friends.swift
- `.body` --calls--> `ContentView`  [INFERRED]
  yoopa/MyApp.swift → yoopa/ContentView.swift
- `.body` --references--> `BlockingBreak`  [INFERRED]
  yoopa/Screens/PermissionsSheet.swift → BlockingSchedule/BlockingBreak.swift

## Import Cycles
- None detected.

## Communities (33 total, 6 thin omitted)

### Community 0 - "YoopaEvent"
Cohesion: 0.05
Nodes (42): AttendanceRecord, EventAttendee, EventInvite, .id, .link, .path, EventInvitePreview, .end (+34 more)

### Community 1 - "HangoutProfileSettings"
Cohesion: 0.23
Nodes (5): HangoutProfile, ProfileAgeSection, .body, .validAge, .ownAgeBands

### Community 2 - "FriendsManager"
Cohesion: 0.09
Nodes (16): Friend, FriendInvite, .id, .link, .path, FriendLocation, FriendsDatabase, Friendship (+8 more)

### Community 3 - "ProximityMonitor"
Cohesion: 0.07
Nodes (20): Hangout, Person, HangoutRecord, .duration, .id, ProximityMonitor, .alertsEnabled, .appsLocked (+12 more)

### Community 4 - "View"
Cohesion: 0.09
Nodes (16): CoreImage.CIFilterBuiltins, .body, AddFriendSheet, .body, .qrCard, FriendRow, .body, FriendStatus (+8 more)

### Community 5 - "ProximityRuntime"
Cohesion: 0.21
Nodes (3): ContentView, .body, ProximityRuntime

### Community 6 - "BlockingBreak"
Cohesion: 0.10
Nodes (15): BlockingBreak, .duration, .isValid, .schedule, BlockingSchedule, .defaults, .lockExpiry, .window (+7 more)

### Community 7 - "Color"
Cohesion: 0.14
Nodes (11): FrostLayer, .body, GlassGlow, .body, GlowBlob, GlowFrost, GlowLayout, GlowPalette (+3 more)

### Community 8 - "LiveHangoutScreen"
Cohesion: 0.07
Nodes (27): HangoutAgeBand, adult, child, .label, teen, youngAdult, HangoutIdeaContext, HangoutIdeaService (+19 more)

### Community 9 - "ShapeStyle"
Cohesion: 0.08
Nodes (24): ShapeStyle, .ypAvatar, .ypBackground, .ypGlassBase, .ypMapBase, .ypOnGlass, .ypOrange, .ypOrangeText (+16 more)

### Community 10 - "AvatarView"
Cohesion: 0.20
Nodes (7): AvatarView, .body, Decoration, border, none, ring, .body

### Community 11 - "HangoutBubble"
Cohesion: 0.18
Nodes (7): HangoutBubble, .avatarSize, .bubbleSize, .extra, .isDuo, .overlap, .visible

### Community 12 - "Events.swift"
Cohesion: 0.20
Nodes (11): CoreLocation, FamilyControls, FirebaseAuth, FirebaseCore, GoogleSignIn, MapKit, Observation, SwiftUI (+3 more)

### Community 13 - "ContentState"
Cohesion: 0.15
Nodes (4): ProximityActivityAttributes, ContentState, ProximityActivityAttributes, ContentState

### Community 14 - "YoopaActivity"
Cohesion: 0.20
Nodes (4): YoopaActivity, .body, YoopaActivityBundle, .body

### Community 15 - "HangoutCard"
Cohesion: 0.26
Nodes (7): FriendPin, .coordinate, HangoutCard, .coordinate, Departure, .id, PersonChip

### Community 16 - "MainShell"
Cohesion: 0.09
Nodes (17): MainShell, .body, .events, .friendPins, .friends, .handle, .hangoutCard, .locations (+9 more)

### Community 17 - "index.js"
Cohesion: 0.11
Nodes (20): ageLabels, { defineSecret }, { getDatabase }, hangoutIdea(), { HttpsError, onCall }, { initializeApp }, openRouterKey, readContext() (+12 more)

### Community 18 - "Font"
Cohesion: 0.31
Nodes (3): Font, SectionLabel, .body

### Community 19 - "LocationUploadManager"
Cohesion: 0.09
Nodes (10): LocationUpload, LocationUploadManager, .isLocationPaused, .isUploadingLocation, LegacyDebugView, .body, .friends, .manager (+2 more)

### Community 20 - "ContentView"
Cohesion: 0.15
Nodes (3): MyApp, .body, YoopaAppDelegate

### Community 23 - "FriendsError"
Cohesion: 0.15
Nodes (12): EventsError, alreadyJoined, ended, .errorDescription, invalid, FriendsError, alreadyFriends, .errorDescription (+4 more)

### Community 26 - "ProfileScreen"
Cohesion: 0.24
Nodes (5): ProfileScreen, .hours, .stats, ProfileStat, .body

### Community 27 - "BlockingBreak.swift"
Cohesion: 0.22
Nodes (5): ActivityKit, DeviceActivity, Foundation, ManagedSettings, WidgetKit

### Community 28 - "HomeScreen"
Cohesion: 0.19
Nodes (6): View, LiveHangoutRow, HomeScreen, .body, .emptyState, PersonPin

### Community 30 - "IconTile"
Cohesion: 0.21
Nodes (9): IconTile, .body, Initials, StatusPill, .body, .firstName, .initials, .body (+1 more)

### Community 33 - ".short"
Cohesion: 0.18
Nodes (6): Elapsed, .body, .body, .body, .body, .longest

## Knowledge Gaps
- **128 isolated node(s):** `.id`, `.duration`, `.alertsEnabled`, `.blockingAuthorized`, `.hangoutNeedsShield` (+123 more)
  These have ≤1 connection - possible missing edges or undocumented components. (Counts symbols only; 254 node(s) total have ≤1 connection when file, concept and rationale nodes are included.)
- **6 thin communities (<3 nodes) omitted from report** — run `graphify query` to explore isolated nodes.

## Suggested Questions
_Questions this graph is uniquely positioned to answer:_

- **Why does `View` connect `HomeScreen` to `YoopaEvent`, `HangoutProfileSettings`, `FriendsManager`, `ProximityMonitor`, `View`, `ProximityRuntime`, `BlockingBreak`, `Color`, `LiveHangoutScreen`, `AvatarView`, `HangoutBubble`, `YoopaActivity`, `MainShell`, `Font`, `LocationUploadManager`, `ProfileScreen`, `AuthenticationView`, `IconTile`, `.short`?**
  _High betweenness centrality (0.242) - this node is a cross-community bridge._
- **Are the 7 inferred relationships involving `ProximityMonitor` (e.g. with `ProximityRuntime` and `.body`) actually correct?**
  _`ProximityMonitor` has 7 INFERRED edges - model-reasoned connections that need verification._
- **What connects `.id`, `.duration`, `.alertsEnabled` to the rest of the system?**
  _128 weakly-connected nodes found - possible documentation gaps or missing edges._
- **Should `YoopaEvent` be split into smaller, more focused modules?**
  _Cohesion score 0.05407111298127498 - nodes in this community are weakly interconnected._
- **Why does `ProximityMonitor` connect `ProximityMonitor` to `FriendsManager`, `ProximityRuntime`, `Events.swift`, `MainShell`, `LocationUploadManager`, `ContentView`?**
  _High betweenness centrality (0.123) - this node is a cross-community bridge._
- **Should `FriendsManager` be split into smaller, more focused modules?**
  _Cohesion score 0.09025974025974026 - nodes in this community are weakly interconnected._
- **Why does `MainShell` connect `MainShell` to `YoopaEvent`, `FriendsManager`, `ProximityMonitor`, `ProximityRuntime`, `BlockingBreak`, `LiveHangoutScreen`, `Events.swift`, `HangoutCard`, `LocationUploadManager`, `HomeScreen`?**
  _High betweenness centrality (0.119) - this node is a cross-community bridge._