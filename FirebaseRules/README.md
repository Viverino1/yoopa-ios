# Groups database rules (draft)

`groups.rules.json` covers only the new `groups` and `userGroups` nodes. Merge them into your existing
Realtime Database rules; the `friendships`, `locations`, `invites` and `profilePhotos` rules are not repeated.

What the rules enforce:

- Only members (joined or invited) can read a group; you can only read your own `userGroups` index.
- Creating a group requires you to be its owner and a joined member. Everyone else starts invited
  (`joined: false`) and must be your friend (`friendships/{a}:{b}` without `removedAt`).
- Invited people can accept (`joined: true`) or remove themselves. Nobody can remove someone else.
- Joined members can invite more friends, add/remove no-lock windows, propose apps and veto (delete) apps.
- Each person can only write their own app approval, so approvals can't be forged.

Test with the Rules Playground before deploying.
