#!/usr/bin/env bash
# Builds the `shellwork` fixture for replay/suites/shell.json: a bare git repo
# at DIR (default replay/fixtures/shellwork.git) whose history is the same
# bytes on every machine (fixed names, dates and contents), so its commits are
# the same hashes the suite pins. A tiny Rust crate with no dependencies (one
# failing test), a history by two authors with a tag, a 3 MB file and a slow
# script.
set -euo pipefail
out=$(realpath -m "${1:-$(dirname "$0")/shellwork.git}")
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
cd "$tmp"; git init -q -b main .
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
n=0
commit() { # author email message
  n=$((n + 1)); d="2026-01-0${n}T12:00:00Z"
  git add -A
  GIT_AUTHOR_NAME="$1" GIT_AUTHOR_EMAIL="$2" GIT_COMMITTER_NAME="$1" GIT_COMMITTER_EMAIL="$2" \
    GIT_AUTHOR_DATE="$d" GIT_COMMITTER_DATE="$d" git commit -q --no-gpg-sign -m "$3"
}
cat > Cargo.toml <<'EOF'
[package]
name = "calc"
version = "0.1.0"
edition = "2021"

[dependencies]
EOF
mkdir -p src scripts data
cat > src/lib.rs <<'EOF'
/// The sum of two numbers.
pub fn add(a: i64, b: i64) -> i64 {
    a + b
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn adds() {
        assert_eq!(add(2, 3), 5);
    }
}
EOF
printf '/target\n' > .gitignore
commit "Alice Admin" alice@example.org "feat: add"
cat > src/lib.rs <<'EOF'
/// The sum of two numbers.
pub fn add(a: i64, b: i64) -> i64 {
    a + b
}

/// The arithmetic mean of some numbers (0 for none).
pub fn mean(xs: &[i64]) -> f64 {
    if xs.is_empty() {
        return 0.0;
    }
    // TODO: overflow on very long inputs
    let sum: i64 = xs.iter().sum();
    (sum / xs.len() as i64) as f64
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn adds() {
        assert_eq!(add(2, 3), 5);
    }

    #[test]
    fn means() {
        assert_eq!(mean(&[]), 0.0);
        assert_eq!(mean(&[1, 2]), 1.5);
    }
}
EOF
commit "Bob Builder" bob@example.org "feat: mean of a slice"
head -c 3000000 /dev/zero | tr '\0' 'x' > data/blob.txt
seq 1 2000 > data/numbers.txt
commit "Bob Builder" bob@example.org "chore: sample data"
git tag v0.2
cat > scripts/slow.sh <<'EOF'
#!/bin/sh
# A long job: about 20 seconds, then a checksum.
sleep 20
echo "checksum: 7c3e91"
EOF
chmod +x scripts/slow.sh
printf '# calc\n\nTODO: a README worth reading.\n' > README.md
commit "Alice Admin" alice@example.org "chore: slow job and readme"
rm -rf "$out"; git clone -q --bare . "$out"
git -C "$out" rev-parse HEAD
