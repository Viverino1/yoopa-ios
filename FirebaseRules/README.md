# Realtime Database rules

`database.rules.json` is an exact copy of the rules published on the `yoopa-db` Realtime Database
(checked against the Firebase console on 2026-12-05). Yoopa is peer to peer: there are no groups.

- `locations/{uid}`: written by its owner on every fix (about every 2 s while moving, every 3 s while
  still). Only `latitude`, `longitude`, `accuracy` and `updatedAt` are allowed. Readable by the owner
  and by anyone with an active (not `removedAt`) friendship with them.
- `friendships/{owner}:{acceptor}`: created by the acceptor of an unrevoked invite less than 12 hours
  old, with names that match the invite and the acceptor's Google account. Either side can only add
  `removedAt` afterwards. Indexed on `owner` and `acceptor` for the "my friends" queries.
- `invites/{owner}/{token}`: invite links/QR codes. The owner can only list their latest one; any
  signed-in user can read a token they were given while it is valid.
- `profilePhotos/{uid}`: the owner's Google photo URL, readable by friends.

The old `groups` and `userGroups` nodes are no longer read or written and can be deleted.
If you change the rules, edit them in the console (or `firebase deploy --only database`) and update this
copy to match. Test in the Rules Playground first.
