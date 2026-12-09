// What changed in each of the last releases, for What's New inside the app: the release being
// built (since the last tag) and the 14 before it, newest first, each with its commits' own
// subjects (merges left out), the same words as on GitHub's Releases page.
//   bun scripts/release-notes.ts <version> <build> > ReleaseNotes.json
import { $ } from 'bun';

const [version, build] = process.argv.slice(2);
if (!version || !build) throw new Error('usage: release-notes.ts <version> <build>');

const subjects = async (range: string) =>
  (await $`git log --no-merges --format=%s ${range}`.text())
    .split('\n')
    .map((s) => s.trim())
    .filter(Boolean);
const dateOf = async (ref: string) => (await $`git log -1 --format=%cs ${ref}`.text()).trim();

const tags = (await $`git tag -l ${'v0.1.*'} --sort=-v:refname`.text()).split('\n').filter(Boolean);
const notes = [
  {
    version,
    build: Number(build),
    date: new Date().toISOString().slice(0, 10),
    changes: tags[0] ? await subjects(`${tags[0]}..HEAD`) : [],
  },
];
for (const [i, tag] of tags.slice(0, 14).entries()) {
  const previous = tags[i + 1];
  notes.push({
    version: tag.slice(1),
    build: Number(tag.split('.').at(-1)),
    date: await dateOf(tag),
    changes: previous ? await subjects(`${previous}..${tag}`) : [],
  });
}
console.log(
  JSON.stringify(
    notes.filter((n) => n.changes.length),
    null,
    2,
  ),
);
