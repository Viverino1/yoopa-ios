# Realtime Database rules

`database.rules.json` defines the rules for the `yoopa-db` Realtime Database. Yoopa is peer to peer and has no groups.

- `locations/{uid}`: written by its owner on every fix (about every 2 s while moving, every 3 s while
  still). Only `latitude`, `longitude`, `accuracy` and `updatedAt` are allowed. Readable by the owner
  and by anyone with an active (not `removedAt`) friendship with them.
- `friendships/{owner}:{acceptor}`: created by the acceptor of an unrevoked invite less than 12 hours
  old, with names that match the invite and the acceptor's Google account. Either side can only add
  `removedAt` afterwards. Indexed on `owner` and `acceptor` for the "my friends" queries.
- `invites/{owner}/{token}`: invite links/QR codes. The owner can only list their latest one; any
  signed-in user can read a token they were given while it is valid.
- `profilePhotos/{uid}`: the owner's Google photo URL, readable by friends.
- `hangoutAgeBands/{uid}`: an optional age range, written by the owner and readable by active friends.
- `hangoutIdeaQuota/{uid}`: short-term request counters used only by the Cloud Function via the Admin SDK.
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


## Hangout suggestions

Set `OPENROUTER_API_KEY` in Cloud Secret Manager using `firebase functions:secrets:set OPENROUTER_API_KEY --project yoopa-db`.
From the repository root, install dependencies with `npm ci --prefix FirebaseFunctions` and deploy the callable with
`firebase deploy --only functions:hangoutIdea --project yoopa-db`. Deploy the database rules separately with
`firebase deploy --only database --project yoopa-db` to enable optional friend age ranges.
