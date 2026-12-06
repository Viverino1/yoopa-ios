# Graph Report - yoopa  (2026-12-06)

## Corpus Check
- 43 files · ~25,150 words
- Verdict: corpus is large enough that graph structure adds value.
- Unclassified: 13 file(s) not represented in the graph (top: .plist 5, .entitlements 3, (none) 1)

## Summary
- 710 nodes · 1599 edges · 36 communities (26 shown, 10 thin omitted)
- Extraction: 90% EXTRACTED · 10% INFERRED · 0% AMBIGUOUS · INFERRED: 154 edges (avg confidence: 0.85)
- Token cost: 0 input · 0 output

## Graph Freshness
- Built from commit: `eb9a257b`
- Run `git rev-parse HEAD` and compare to check if the graph is stale.
- Run `graphify update .` after code changes (no API cost).

## Community Hubs (Navigation)
- YoopaEvent
- HangoutProfileSettings
- FriendsManager
- ProximityMonitor
- View
- SwiftUI
- BlockingBreak
- Color
- LiveHangoutScreen
- ShapeStyle
- View
- HangoutBubble
- YoopaActivity
- ProximityRuntime
- FriendsError
- HangoutCard
- MainShell
- index.js
- Font
- LocationUploadManager
- .uploadLocationIfNeeded
- AGENTS.md
- README.md
- ContentState
- HangoutIdeaContext
- HangoutPlace
- ProfileScreen
- BackgroundWork
- HomeScreen
- HangoutAgeBand
- .from
- LegacyDebugView
- YoopaAppDelegate
- .short
- .body
- IdeaRequest

## God Nodes (most connected - your core abstractions)
1. `ProximityMonitor` - 55 edges
2. `LocationUploadManager` - 35 edges
3. `YoopaEvent` - 34 edges
4. `FriendsManager` - 34 edges
5. `MainShell` - 34 edges
6. `ProximityRuntime` - 27 edges
7. `EventsManager` - 26 edges
8. `CreateEventSheet` - 24 edges
9. `ShapeStyle` - 23 edges
10. `LiveHangoutScreen` - 22 edges

## Surprising Connections (you probably didn't know these)
- `.body` --references--> `BlockingBreak`  [INFERRED]
  yoopa/Screens/PermissionsSheet.swift → BlockingSchedule/BlockingBreak.swift
- `.friendPins` --references--> `FriendsManager`  [INFERRED]
  yoopa/Screens/MainShell.swift → yoopa/Friends.swift
- `.hours` --references--> `HangoutRecord`  [INFERRED]
  yoopa/Screens/ProfileScreen.swift → yoopa/ProximityMonitor.swift
- `.hangoutsThisMonth` --references--> `ProximityMonitor`  [INFERRED]
  yoopa/Screens/FriendsScreen.swift → yoopa/ProximityMonitor.swift
- `.hangoutCard` --references--> `ProximityMonitor`  [INFERRED]
  yoopa/Screens/MainShell.swift → yoopa/ProximityMonitor.swift

## Import Cycles
- None detected.

## Communities (36 total, 10 thin omitted)

### Community 0 - "YoopaEvent"
Cohesion: 0.08
Nodes (31): AttendanceRecord, EventAttendee, EventInvite, .id, .link, .path, EventInvitePreview, .end (+23 more)

### Community 1 - "HangoutProfileSettings"
Cohesion: 0.21
Nodes (6): HangoutProfile, HangoutProfileSettings, .body, .sharingKey, .validAge, .ownAgeBands

### Community 2 - "FriendsManager"
Cohesion: 0.09
Nodes (16): Friend, FriendInvite, .id, .link, .path, FriendLocation, FriendsDatabase, Friendship (+8 more)

### Community 3 - "ProximityMonitor"
Cohesion: 0.09
Nodes (15): Hangout, Person, HangoutRecord, .duration, .id, ProximityMonitor, .alertsEnabled, .appsLocked (+7 more)

### Community 4 - "View"
Cohesion: 0.08
Nodes (22): .body, AddFriendSheet, .body, .qrCard, FriendRow, .body, FriendsScreen, .body (+14 more)

### Community 5 - "SwiftUI"
Cohesion: 0.07
Nodes (26): ActivityKit, CoreImage.CIFilterBuiltins, CoreLocation, DeviceActivity, FamilyControls, FirebaseAuth, FirebaseCore, Foundation (+18 more)

### Community 6 - "BlockingBreak"
Cohesion: 0.10
Nodes (15): BlockingBreak, .duration, .isValid, .schedule, BlockingSchedule, .defaults, .lockExpiry, .window (+7 more)

### Community 7 - "Color"
Cohesion: 0.09
Nodes (19): AvatarView, .body, Decoration, border, none, ring, FrostLayer, .body (+11 more)

### Community 8 - "LiveHangoutScreen"
Cohesion: 0.16
Nodes (7): LiveHangoutScreen, .body, .latestDeparture, .leaveEarly, .memberRow, .members, .live

### Community 9 - "ShapeStyle"
Cohesion: 0.08
Nodes (24): ShapeStyle, .ypAvatar, .ypBackground, .ypGlassBase, .ypMapBase, .ypOnGlass, .ypOrange, .ypOrangeText (+16 more)

### Community 10 - "View"
Cohesion: 0.10
Nodes (17): IconTile, .body, StatusPill, .body, View, CreateEventSheet, .addressField, .body (+9 more)

### Community 11 - "HangoutBubble"
Cohesion: 0.18
Nodes (7): HangoutBubble, .avatarSize, .bubbleSize, .extra, .isDuo, .overlap, .visible

### Community 12 - "YoopaActivity"
Cohesion: 0.18
Nodes (4): YoopaActivity, .body, YoopaActivityBundle, .body

### Community 14 - "FriendsError"
Cohesion: 0.15
Nodes (12): EventsError, alreadyJoined, ended, .errorDescription, invalid, FriendsError, alreadyFriends, .errorDescription (+4 more)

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
Cohesion: 0.19
Nodes (4): LocationUploadManager, .isLocationPaused, .isUploadingLocation, .settings

### Community 24 - "HangoutIdeaContext"
Cohesion: 0.31
Nodes (5): HangoutIdeaContext, HangoutIdeaService, Completion, Result, .promptCard

### Community 25 - "HangoutPlace"
Cohesion: 0.18
Nodes (9): HangoutPlace, automatic, cafe, college, home, .id, library, park (+1 more)

### Community 26 - "ProfileScreen"
Cohesion: 0.22
Nodes (6): ProfileScreen, .hours, .longest, .stats, ProfileStat, .body

### Community 28 - "HomeScreen"
Cohesion: 0.25
Nodes (4): HomeScreen, .body, .emptyState, PersonPin

### Community 29 - "HangoutAgeBand"
Cohesion: 0.25
Nodes (6): HangoutAgeBand, adult, child, .label, teen, youngAdult

### Community 30 - ".from"
Cohesion: 0.29
Nodes (5): Initials, .firstName, .initials, .body, .identity

### Community 31 - "LegacyDebugView"
Cohesion: 0.29
Nodes (5): LegacyDebugView, .body, .friends, .manager, .proximity

## Knowledge Gaps
- **129 isolated node(s):** `ManagedSettings`, `.duration`, `.isValid`, `.schedule`, `.defaults` (+124 more)
  These have ≤1 connection - possible missing edges or undocumented components. (Counts symbols only; 257 node(s) total have ≤1 connection when file, concept and rationale nodes are included.)
- **10 thin communities (<3 nodes) omitted from report** — run `graphify query` to explore isolated nodes.

## Suggested Questions
_Questions this graph is uniquely positioned to answer:_

- **Why does `View` connect `View` to `YoopaEvent`, `HangoutProfileSettings`, `FriendsManager`, `View`, `SwiftUI`, `BlockingBreak`, `Color`, `LiveHangoutScreen`, `HangoutBubble`, `YoopaActivity`, `MainShell`, `Font`, `ProfileScreen`, `HomeScreen`, `LegacyDebugView`?**
  _High betweenness centrality (0.243) - this node is a cross-community bridge._
- **Are the 7 inferred relationships involving `ProximityMonitor` (e.g. with `ProximityRuntime` and `.body`) actually correct?**
  _`ProximityMonitor` has 7 INFERRED edges - model-reasoned connections that need verification._
- **What connects `ManagedSettings`, `.duration`, `.isValid` to the rest of the system?**
  _129 weakly-connected nodes found - possible documentation gaps or missing edges._
- **Should `YoopaEvent` be split into smaller, more focused modules?**
  _Cohesion score 0.07991718426501035 - nodes in this community are weakly interconnected._
- **Why does `ProximityMonitor` connect `ProximityMonitor` to `YoopaAppDelegate`, `FriendsManager`, `View`, `SwiftUI`, `ProximityRuntime`, `MainShell`, `LegacyDebugView`?**
  _High betweenness centrality (0.125) - this node is a cross-community bridge._
- **Are the 5 inferred relationships involving `FriendsManager` (e.g. with `ProximityRuntime` and `.friend`) actually correct?**
  _`FriendsManager` has 5 INFERRED edges - model-reasoned connections that need verification._
- **Should `FriendsManager` be split into smaller, more focused modules?**
  _Cohesion score 0.09025974025974026 - nodes in this community are weakly interconnected._