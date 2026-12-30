# Tack and rom trial

This isolated flake uses tack 1.0.1 from the same Nixpkgs revision as nix-pilot. The two source pins start at the revisions in the main flake lock. The main flake and its build commands remain unchanged.

From the repository root, enter the trial shell with Fish.

```sh
nix develop ./experiments/tack --command fish
```

Build the trial with rom from the repository root.

```sh
rom build ./experiments/tack#default -- --no-link
```

The result records the tack, rom and Fish versions and checks that the pinned nib source is available. To read it, build with a result link.

```sh
rom build ./experiments/tack#default -- --out-link result-tack-trial
cat result-tack-trial
```

To manage the trial pins, run tack inside the trial directory.

```sh
cd experiments/tack
tack look
tack update
```

Review the lock diff before committing. Updating these pins leaves the main flake lock untouched. The CI check initializes a temporary tack project, compares its resolver to the checked-in resolver, and checks a freshly resolved nib pin against the trial lock.

The resolver is the unmodified [tack v1.0.1 resolver](https://github.com/manic-systems/tack/blob/v1.0.1/.tack/default.nix), distributed under EUPL-1.2. See LICENSE.tack.
