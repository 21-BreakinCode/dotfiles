// Reading from Git, with no view state: each function takes a `git(args)` runner
// and returns plain data. Nothing here fetches, so it all reads the last fetch.
import { changedFiles, parseLog, commitFiles, githubRepo } from "./model.js";

const NO_HELPERS = ["--no-renames", "--no-ext-diff", "--no-textconv"];
const LOG_FORMAT = "--format=%H%x00%h%x00%an%x00%ae%x00%at%x00%s%x00%b%x1e";

const lines = (text) => text.split("\n").filter(Boolean);

export async function readStatus(git) {
  const status = await git([
    "status",
    "--porcelain=v1",
    "-z",
    "--no-renames",
    "--untracked-files=all",
  ]);
  if (status.code !== 0) throw Error(status.stderr || "Cannot read changes");

  const staged = await git(["diff", "--cached", "--numstat", "-z", ...NO_HELPERS]);
  const unstaged = await git(["diff", "--numstat", "-z", ...NO_HELPERS]);
  if (staged.code !== 0) throw Error(staged.stderr || "Cannot read change statistics");
  if (unstaged.code !== 0) throw Error(unstaged.stderr || "Cannot read change statistics");

  const head = await git(["rev-parse", "--verify", "HEAD"]);
  return {
    files: changedFiles(status.stdout, [staged.stdout, unstaged.stdout]),
    hasHead: head.code === 0,
  };
}

// The current branch, and "owner/repo" when origin is on GitHub.
export async function readBranchAndRepo(git) {
  const branch = await git(["rev-parse", "--abbrev-ref", "HEAD"]);
  // shortcut: only GitHub remotes get a commit link, upgrade when another host is needed.
  const origin = await git(["remote", "get-url", "origin"]);
  return {
    branch: branch.code === 0 ? branch.stdout.trim() : null,
    repo: origin.code === 0 ? githubRepo(origin.stdout) : null,
  };
}

// What to compare HEAD with: its upstream, or on a branch never pushed, the
// remote's default branch. Null with neither.
// shortcut: a branch pushed without an upstream compares with the default branch, upgrade by also trying <remote>/<branch>.
async function comparisonRef(git) {
  const upstream = await git(["rev-parse", "--abbrev-ref", "--symbolic-full-name", "@{u}"]);
  if (upstream.code === 0) return { ref: "@{u}", name: upstream.stdout.trim() };

  const ref = "refs/remotes/origin/HEAD";
  const defaultBranch = await git(["symbolic-ref", "--short", ref]);
  if (defaultBranch.code === 0 && defaultBranch.stdout.trim()) {
    return { ref, name: defaultBranch.stdout.trim() };
  }
  return null;
}

// The files and commits HEAD has over that ref. `previous` is the last result:
// this runs with every status poll, and only a new commit or fetch can change it.
export async function readCommitted(git, previous, fileLimit) {
  try {
    const against = await comparisonRef(git);
    if (!against) return null;

    const base = await git(["merge-base", "HEAD", against.ref]);
    const head = await git(["rev-parse", "--verify", "HEAD"]);
    if (base.code !== 0 || head.code !== 0) return null;
    const from = base.stdout.trim();
    const key = `${from}:${head.stdout.trim()}`;
    if (previous?.key === key) return previous;

    const numstat = await git(["diff", ...NO_HELPERS, "--numstat", "-z", from, "HEAD"]);
    const names = await git(["diff", ...NO_HELPERS, "--name-status", "-z", from, "HEAD"]);
    const commits = await git(["rev-list", `${from}..HEAD`]);
    if (numstat.code !== 0 || names.code !== 0 || commits.code !== 0) return null;

    const files = commitFiles(numstat.stdout, names.stdout);
    return {
      key,
      base: from,
      ref: against.ref,
      name: against.name,
      total: files.length,
      files: files.slice(0, fileLimit),
      unpushed: new Set(lines(commits.stdout)),
    };
  } catch {
    return null;
  }
}

// The remote's default branch: its name, how far behind it we are, and which
// commits it lacks. Null when the clone never recorded one.
export async function readRemoteHead(git, committed) {
  const remote = committed?.name.split("/")[0] ?? "origin";
  const ref = `refs/remotes/${remote}/HEAD`;
  const target = await git(["symbolic-ref", "--short", ref]);
  if (target.code !== 0 || !target.stdout.trim()) return null;

  const base = await git(["merge-base", "HEAD", ref]);
  if (base.code !== 0) return null;
  const behind = await git(["rev-list", "--count", `HEAD..${ref}`]);
  const ahead = await git(["rev-list", `${base.stdout.trim()}..HEAD`]);
  if (behind.code !== 0 || ahead.code !== 0) return null;

  return {
    name: `${remote}/HEAD`,
    target: target.stdout.trim(),
    behind: Number(behind.stdout) || 0,
    ahead: new Set(lines(ahead.stdout)),
  };
}

// How many commits the compared ref has that HEAD lacks.
export async function readBehind(git, committed) {
  if (!committed) return 0;
  const behind = await git(["rev-list", "--count", `HEAD..${committed.ref}`]);
  return behind.code === 0 ? Number(behind.stdout) || 0 : 0;
}

// Git's own graph of the checked-out commit, its upstream, and the local and
// remote default branch. `previous` is returned as is while none of those moved.
export async function readBranchTree(git, previous, limit = 60) {
  const read = async (args) => {
    const result = await git(args);
    return result.code === 0 ? result.stdout.trim() : null;
  };
  const head = await read(["rev-parse", "--verify", "HEAD"]);
  if (!head) throw Error("Cannot read HEAD");
  const short = await read(["rev-parse", "--short", "HEAD"]);
  const branch = await read(["symbolic-ref", "--quiet", "--short", "HEAD"]);
  const upstream = await read(["rev-parse", "--abbrev-ref", "--symbolic-full-name", "@{u}"]);

  const remoteDefaultOf = (remote) =>
    read(["symbolic-ref", "--short", `refs/remotes/${remote}/HEAD`]);
  let remote = upstream?.split("/")[0] ?? "origin";
  let remoteDefault = await remoteDefaultOf(remote);
  if (!remoteDefault && remote !== "origin") {
    remote = "origin";
    remoteDefault = await remoteDefaultOf(remote);
  }
  const localName = remoteDefault?.slice(remote.length + 1);
  const hashOf = (ref) => read(["rev-parse", "--verify", "--quiet", `${ref}^{commit}`]);
  const localHash = localName ? await hashOf(`refs/heads/${localName}`) : null;

  const refs = [
    { name: "HEAD", hash: head },
    { name: upstream, hash: upstream && (await hashOf("@{u}")) },
    { name: remoteDefault, hash: remoteDefault && (await hashOf(remoteDefault)) },
    { name: localName, hash: localHash },
  ].filter((ref) => ref.hash);
  const key = JSON.stringify([branch, refs]);
  if (previous?.key === key) return previous;

  const log = await git([
    "log",
    "--graph",
    "--topo-order",
    "--no-color",
    "--no-show-signature",
    "--format=%x00%H%x00%s",
    "-n",
    String(limit),
    ...new Set(refs.map((ref) => ref.hash)),
    "--",
  ]);
  if (log.code !== 0) throw Error(log.stderr || "Cannot read history");

  const labelsOf = (hash) => [
    ...new Set(refs.filter((ref) => ref.hash === hash).map((ref) => ref.name)),
  ];
  const graphLines = lines(log.stdout).map((line) => {
    const [graph, hash, subject] = line.split("\0");
    return { graph: graph.trimEnd(), hash, subject, labels: hash ? labelsOf(hash) : [] };
  });

  const shown = new Set(graphLines.flatMap((line) => line.labels));
  const notes = [
    !upstream && "no upstream",
    !remoteDefault && `${remote}/HEAD not set: run git remote set-head ${remote} -a`,
    localName && !localHash && `no local ${localName}`,
    ...refs
      .filter((ref) => !shown.has(ref.name))
      .map((ref) => `${ref.name} is older than the ${limit} commits shown`),
  ].filter(Boolean);

  return { key, branch, short, lines: graphLines, notes: [...new Set(notes)] };
}

export async function readLog(git, count, skip) {
  const log = await git([
    "log",
    "--no-color",
    LOG_FORMAT,
    "-n",
    String(count),
    "--skip",
    String(skip),
  ]);
  if (log.code !== 0) throw Error(log.stderr || "Cannot read history");
  return parseLog(log.stdout);
}

export async function readCommitFiles(git, hash) {
  // Together, --numstat and --name-status print only the last, so ask twice.
  const show = (flag) =>
    git(["show", "--diff-merges=first-parent", "--format=", ...NO_HELPERS, flag, "-z", hash]);
  const numstat = await show("--numstat");
  const names = await show("--name-status");
  if (numstat.code !== 0 || names.code !== 0) {
    throw Error(numstat.stderr || names.stderr || "Cannot read commit");
  }
  return commitFiles(numstat.stdout, names.stdout);
}

// Every checkout of the repository, and how many files each one changed.
export async function readWorktrees(git, gitIn) {
  const list = await git(["worktree", "list", "--porcelain"]);
  if (list.code !== 0) return [];
  const worktrees = list.stdout
    .split("\n\n")
    .map((block) => {
      const path = block.match(/^worktree (.+)$/m)?.[1];
      const branch = block.match(/^branch refs\/heads\/(.+)$/m)?.[1] ?? "detached";
      return path && !/^prunable/m.test(block) ? { path, branch } : null;
    })
    .filter(Boolean);
  return Promise.all(
    worktrees.map(async (w) => {
      const status = await gitIn(w.path, ["status", "--porcelain", "--untracked-files=all"]);
      return { ...w, changes: status.code === 0 ? lines(status.stdout).length : 0 };
    }),
  );
}
