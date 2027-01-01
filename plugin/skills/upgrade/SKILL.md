---
name: upgrade
description: Move an app made with hyper_native to a newer version, server and every client together, and find what that changes in it. Use when the user wants to upgrade or update hyper_native, asks what is new or what breaks, when `npm run dev` or `create.mjs` warns about versions, or when an app lacks a built-in component that the documentation has.
---

# Upgrade an app

The server and every client move to the same version in one go. Then you go through each version in between, since a change in
an older one affects the app as much as the newest.

## 1. Know where you start

```bash
node "${CLAUDE_PLUGIN_ROOT}/skills/upgrade/scripts/set-version.mjs" --dir .
```

This prints the version of each part. If they differ, start from the oldest.

The target is the newest release, which `gh release view --repo mtwichel/hyper_native` or its page on GitHub names. This plugin
describes its own version, in `${CLAUDE_PLUGIN_ROOT}/.claude-plugin/plugin.json`. If that is older, ask the user to update the
plugin first and start again: `claude plugin marketplace update hyper-native`, then `claude plugin update hyper-native@hyper-native`.

Work on a clean git branch, so that the user can review and undo it. Ask before you commit or stash what is theirs. Run `npm test`
before you change anything, and note what fails already.

## 2. Get the library's history

In a temporary folder, not in the app:

```bash
git clone --quiet https://github.com/mtwichel/hyper_native.git
```

`git -C hyper_native show v<target>:CHANGELOG.md` has what may break in each version, and what to do. If that version has no such
file, take the newest one: `git show origin/main:CHANGELOG.md`. The clone also answers what the changelog doesn't, with
`git diff v<old> v<target> -- docs/protocol.md`.

## 3. Go through every version

From the oldest to the target, one version after the other. For each point under "Changes that may affect your app":

1. Search the server **and** every client for what it names. Read the code that you find. Don't judge by the words alone.
2. Change what has one clear answer, such as a renamed argument. List what is a matter of taste, such as a padding, with the file and
   line, and let the user decide.
3. Note the points that don't affect the app too. The report has all of them.

## 4. Change the versions

```bash
node "${CLAUDE_PLUGIN_ROOT}/skills/upgrade/scripts/set-version.mjs" --dir . --version <target>
npm install
```

If it finds no version somewhere, the app names it in another place. Set that by hand. The lock files of the clients follow with their
first build. In `flutter/`, run `flutter pub get`. They belong in the user's next commit.

Now `npm run check` and the builds of step 7 find what TypeScript, Kotlin, Swift and Dart can see. Check it against step 3: an error that
you did not expect means that something was missed.

## 5. Take what the starter has gained

New apps have more than a version number, such as scripts, links that open the app, or build settings. See what changed:

```bash
git -C hyper_native diff v<old> v<target> -- plugin/skills/new-app/template plugin/skills/new-app/scripts/create.mjs
```

It also applies as a patch, for `base` and each client that the app has. Look up the values in the app. A part that the
user changed goes to a `.rej` file, to merge by hand and then delete:

```bash
part=ios   # base, ios, android, flutter or web
template=plugin/skills/new-app/template/$part
git -C hyper_native diff v<old> v<target> --relative=$template/ -- $template |
  sed -e 's/__SLUG__/trip-notes/g; s/__TARGET__/TripNotes/g; s/__NAME__/Trip Notes/g; s/__ID__/com.example.tripnotes/g; s/__PORT__/4100/g' \
      -e 's#\([ab]\)/gitignore#\1/.gitignore#g; s#main/kotlin/MainActivity#main/kotlin/com/example/tripnotes/MainActivity#g' |
  git apply --reject
```

`create.mjs` has the changes to files that Flutter writes, and to an app with a web client. Take over what the changelog or the skills
rely on, above all the scripts in `package.json`. Leave out, and offer, what adds something the user may not want, such as a Mac app.

## 6. Find what the app no longer needs

An older app has its own solution for what the library lacked. Compare:

- Each tag in `server/src/components.d.ts`, with its view in each client, and the built-in tags in the `build-feature` skill
- Each icon that the app registers, and the built-in names
- Helpers, middleware and comments about a workaround in the server, and what is "New" in the changelog

Name each match: the app's component, the built-in one, and what would look or work differently. Don't replace any before the user
agrees.

If both have the same name, the app's own view still wins, in new builds and in installed ones, but TypeScript wants the attributes of
the built-in one. Remove the app's type, and send what both need: `<avatar name={name} {...{ initials }} />`. To then use the built-in look,
the user removes the app's own view from the clients.

Installed apps have the old client. They know the app's own tag, and not the new one, so keep the old view registered and put the
old tag in a `<fallback>`:

```tsx
<avatar name={user.name}>
  <fallback><user-picture name={user.name} /></fallback>
</avatar>
```

A new attribute on an old tag needs no fallback: older clients ignore it. Say what they then show.

## 7. Check

- `npm test`. From the first version with `hyper-native check` on, it also names what a client lacks.
- Build **every** client, with the commands of the `run-and-debug` skill, and open the app in each. Look at the screens that step 3 named.
- If a client can't be built here, say so. Its versions are then changed and not tried.

## 8. Report

1. The versions before and after, for the server and each client
2. For each version in between: what you changed, what the user has to decide, and what does not affect the app
3. The app's own components and icons that the library now has
4. What you built, tested and saw, and what you did not
5. For the release: the server has to keep working with installed apps, so deploy it with the fallbacks before or with the new clients
