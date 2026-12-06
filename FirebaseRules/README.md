# Realtime Database rules

`database.rules.json` is an exact copy of the rules published on the `yoopa-db` Realtime Database
(published from this file on 2026-12-06). Yoopa is peer to peer: there are no groups.

- `locations/{uid}`: written by its owner on every fix (about every 2 s while moving, every 3 s while
  still). Only `latitude`, `longitude`, `accuracy` and `updatedAt` are allowed. Readable by the owner
  and by anyone with an active (not `removedAt`) friendship with them.
- `friendships/{owner}:{acceptor}`: created by the acceptor of an unrevoked invite less than 12 hours
  old, with names that match the invite and the acceptor's Google account. Either side can only add
  `removedAt` afterwards. Indexed on `owner` and `acceptor` for the "my friends" queries.
- `invites/{owner}/{token}`: invite links/QR codes. The owner can only list their latest one; any
  signed-in user can read a token they were given while it is valid.
- `profilePhotos/{uid}`: the owner's Google photo URL, readable by friends.
- `events/{id}`: an event's place (center and radius) and time. Created by its host; only the host
  can delete it. Readable by its members.
- `eventInvites/{id}/{token}`: the event's invite preview (name, host, time). Anyone signed in who has
  the link can read it; it must match the event.
- `eventMembers/{id}/{uid}`: who joined. You can join only with the event's invite token, before it
  ends, and leave any time. The host can remove everyone by deleting the event.
- `userEvents/{uid}/{id}`: the events you're in, readable only by you.
- `eventAttendance/{id}/{uid}`: total seconds you spent inside the event and whether you're there now,
  written by you while you're a member and readable by the host and members.

The old `groups` and `userGroups` nodes are no longer read or written and can be deleted.
If you change the rules, edit them in the console (or `firebase deploy --only database`) and update this
copy to match. Test in the Rules Playground first.
