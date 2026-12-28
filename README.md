# synology-docker

> [!NOTE]
> An unofficial but battle‑tested way to update Docker Engine & Docker Compose on Synology NAS.
>
> Originally forked from [markdumay/synology-docker](https://github.com/markdumay/synology-docker)
>
> As featured on [XDA Developers](https://www.xda-developers.com/your-synology-nas-is-still-running-a-2023-docker-engine-and-one-change-fixes-it/) (December 2026).

[![Tests](https://github.com/telnetdoogie-labs/synology-docker/actions/workflows/tests.yml/badge.svg)](https://github.com/telnetdoogie-labs/synology-docker/actions/workflows/tests.yml) ![Last Commit][synology-docker-last-commit] ![Issues][synology-docker-issues] ![Pull Requests][synology-docker-pulls] ![License][synology-docker-license]

## Why this exists

Synology ships Docker or, as they call it in later versions, "Container Manager"... but it's OLD. Really old.

This repo gives you a **repeatable, reversible, and reasonably safe** way to:

- Update Docker Engine on Synology to the latest
- Update Docker Compose
- Escape Synology’s legacy `db` log driver
- Roll back if something goes sideways

If you’re comfortable with SSH and `sudo`, this is for you.

> [!IMPORTANT]\
> **This is not supported by Synology.**
> You can absolutely break things if you ignore instructions. Always have backups.
> After the upgrade, the ContainerManager UI will no longer work reliably for managing containers or viewing logs.
> Package Center keeps showing Synology's Container Manager version after the upgrade. Turn off automatic updates for Container Manager (Package Center → Settings → Auto-update, or [from the command line](#stop-package-center-from-updating-container-manager)), or a Synology package update may replace the newer Docker Engine. If that happens, run the update again.

### DSM Version

Before using this, update to the most recent DSM version you can. That'll avoid many issues and ensure your kernel minor version is up to date. I can't keep track of all the older minor kernel versions for each platform; it would become unmanageable. Sometimes you'll need to download the latest DSM patch manually, as it may not show as an automatic update for your model. Look for your latest DSM [here](https://www.synology.com/en-us/support/download)

### Nvidia users

If you use the Nvidia runtime, you may need to re‑run:

```bash
nvidia-ctk runtime configure
```

or restart the Nvidia driver **after** running this script.

### Portainer users (seriously, read this)

Portainer currently **persists the original logging driver** used when a container was created. This means:

- Containers created with the `db` logger will _stay broken_ after upgrade
- You **must recreate** them to switch to `local`

> [!TIP]
> 👉 **Fix your loggers before upgrading Docker** or you’ll spend hours recreating containers anyway.

## What this script actually does

At a high level:

1. Downloads official Docker & Compose binaries. With the Docker Engine, it also downloads Docker Buildx (pinned and checked against the checksums its release publishes), which Docker's Engine archive doesn't include. Without Buildx, `docker build` and Compose builds fall back to the deprecated legacy builder
2. Backs up your existing Docker install
3. Stops Docker safely
4. Replaces binaries & config. Buildx is installed next to the Docker binaries and linked into `/usr/local/lib/docker/cli-plugins`, beside Compose. A `docker-buildx` plugin you put there yourself is left alone. If you're already on the latest Docker, Buildx comes with the next Engine update
5. For Docker 28+, installs the `iptable_raw` / `ip6table_raw` kernel modules and loads them before Docker starts (a systemd drop-in on DSM 7, so it survives Container Manager updates). If you're already on the latest Docker, `sudo ./syno_docker_update.sh only_script` moves an older setup over to the drop-in. Before anything is downloaded or backed up, the update checks that modules are installed or published for your kernel and platform, and stops if they aren't. For Docker 29+, it also checks then that the AppArmor profile Docker needs can be installed
6. Keeps Docker's firewall rules in effect. Container Manager's startup script restores the `FORWARD` jumps to `DOCKER-USER` and `DOCKER-FORWARD` once Docker is up, and starts a small guard (`syno_docker_forward_guard.sh`, copied next to that script) that puts them back whenever DSM drops them, for IPv4 and IPv6. With the DSM firewall enabled, DSM rewrites the firewall a few seconds after every container start or stop and drops those jumps; without them, `DOCKER-USER` rules are ignored and `internal: true` networks are not isolated. If you're already on the latest Docker, run `sudo ./syno_docker_update.sh only_script` and then restart Container Manager to get the guard. See [DSM firewall and published ports](#dsm-firewall-and-published-ports) for where the jumps go
7. On models with a 3.x kernel (such as 3.10), repairs Docker's bridge networks. Docker creates each bridge with its own MAC address, and these kernels then drop everything sent to the bridge, so containers on bridge networks can't reach the NAS, the LAN, or the internet. The same guard changes each Docker bridge's address and changes it back, once, which makes the kernel accept it. That covers `docker0` and the bridge of every network, whether Docker created it (`br-...`) or DSM's Docker package did before the update (`docker-...`); bridges for networks created later are done within a few seconds. If you're already on the latest Docker, run `sudo ./syno_docker_update.sh only_script` and then restart Container Manager to get it
8. Restarts Docker

Everything is scripted. Nothing is magic. Rollbacks are built‑in.

## Installation

SSH into your NAS and clone the repo:

```bash
git clone https://github.com/telnetdoogie-labs/synology-docker
cd synology-docker
```

## 🚀 First‑time upgrade (do this once, carefully)

> [!NOTE]
> **TL;DR:** Fix logging → recreate containers → upgrade Docker

### Step 1: Switch Docker’s default log driver

```bash
sudo ./syno_docker_update.sh logger
```

This:

- Sets Docker’s default log driver to `local`
- Restarts Docker

The updater now refuses to install a new Docker engine while any container still uses the removed `db` logger. Fix those containers first: recreate them from their Compose project, or use a migration tool such as [stateful-docker-migration-flow](https://github.com/gundestrup/stateful-docker-migration-flow) to export non‑Compose containers to reviewed Compose projects before recreating them.

Then check which containers are _still_ using `db`:

```bash
./syno_docker_list_containers.sh
```

Example output:

```
Container            Compose_Location                               Logger
-------------------  ---------------------------------------------- -------
/transmission        /volume1/docker/downloader/docker-compose.yml  db
/jellyfin            /volume1/docker/jellyfin/docker-compose.yml    db
/dozzle              /volume1/docker/dozzle/docker-compose.yml      local
```

### Step 2: Recreate containers still using `db`

For **each** compose‑managed container using `db`:

```bash
cd /volume1/docker/jellyfin
docker-compose up -d --force-recreate
```

For a **non‑Compose** container, `syno_docker_list_containers.sh` prints a best‑guess `docker run` command you can adapt manually. It covers the common settings and lists any others it finds, so you can add them. If an earlier version gave you a command with a path like `/volume1/@docker/volumes/NAME/_data`, use `NAME` instead: with the path, Docker sees the volume as unused, and `docker volume prune` can delete its data. For a safer path, the companion tool [stateful-docker-migration-flow](https://github.com/gundestrup/stateful-docker-migration-flow) generates a reviewed Compose project per container (private `.env`, manifest tracking, typed `RECREATE` confirmation) so a non‑Compose container can be brought under Compose management:

```bash
# On the NAS, with the migration tool checked out:
./sdmf            # guided menu: inventory -> export -> validate -> recreate
```

Re‑run `syno_docker_list_containers.sh` until **everything** says `local`. The listing includes stopped containers, so `db`-logger failures remain visible.

> Containers created via `docker run` will show a _best‑guess_ recreate command, including environment values inline. Review it before running — for anything sensitive or non‑trivial, prefer the migration tool above.

### Step 3: Upgrade Docker & Compose

```bash
sudo ./syno_docker_update.sh update
```

If you did the logger step correctly, containers should come back automatically.

## 🔁 Future updates (easy mode)

Once you’ve crossed the logging hurdle, updates are simple:

```bash
cd synology-docker
git pull
sudo ./syno_docker_update.sh update
```

### Stop Package Center from updating Container Manager

```bash
sudo ./syno_docker_update.sh disable_autoupdate
```

This affects only Container Manager (or Docker on older versions). DSM has no documented command to turn off updates for one package, so the script puts `9999` in front of the version in the package's `INFO` file. Package Center then shows a version like `999924.0.2-1535` and finds no newer one, so it doesn't offer manual updates either. Containers keep running.

To go back, for example, before a major DSM upgrade or to update Container Manager yourself, run `sudo ./syno_docker_update.sh enable_autoupdate`. Reinstalling or updating the package also resets it, so run `disable_autoupdate` again afterward.

### Lots of containers?

The update has to stop Container Manager, and Synology's stop can give up early if a container is slow to shut down (one container ignoring SIGTERM is enough). If you run many containers, stop them yourself before updating; the script's stop step then has little left to do and finishes in seconds.

If the stop does time out, the script stops before replacing anything and shows the package status. Wait for the stop to finish (or stop the stuck container), check `sudo synopkg status ContainerManager`, then run the update again.

### Docker won't start after an update?

`restore` works even when Container Manager is stopped or won't start, so you can roll back without reinstalling the package:

```bash
sudo ./syno_docker_update.sh restore --backup docker_backup_YYYYMMDD_HHMMSS.tgz
```

## Usage

```bash
sudo ./syno_docker_update.sh [OPTIONS] COMMAND
```

### Commands

| Command         | Description                                                  |
| --------------- | ------------------------------------------------------------ |
| `backup`        | Backup Docker binaries & config                              |
| `download PATH` | Download Docker, Compose & Buildx binaries                   |
| `install PATH`  | Install from downloaded files                                |
| `restore`       | Restore from backup (works with Container Manager stopped)   |
| `logger`        | Update logging driver only                                   |
| `disable_autoupdate` | Stop Package Center from updating Container Manager   |
| `enable_autoupdate`  | Let Package Center update Container Manager again     |
| `update`        | Full backup + update                                         |
| `start`         | Start Container Manager, reporting why if it doesn't come up |
| `stop`          | Stop Container Manager, waiting for it to finish             |

## Options

| Option              | Description                                                                         |
| ------------------- | ----------------------------------------------------------------------------------- |
| `--docker VERSION`  | Target Docker version                                                               |
| `--compose VERSION` | Target Compose version                                                              |
| `--backup NAME`     | Backup file name                                                                    |
| `--force`           | Skip confirmation and compatibility checks; allow an explicitly requested downgrade |
| `--stage`           | Download and extract without installing; print the retained staging path            |
| `--skip-iptables`   | Don't check for / install iptables modules                                          |
| `--fuse-overlayfs`  | Switch storage to fuse-overlayfs (see below)                                        |

## DSM firewall and published ports

By default, the guard puts Docker's `FORWARD` jumps first, ahead of DSM's `-j FORWARD_FIREWALL`. That is standard Docker behavior: Docker's rules accept traffic to published container ports before the DSM firewall sees it, so DSM firewall rules don't apply to those ports. Filter that traffic in `DOCKER-USER` instead.

To make published ports pass the DSM firewall first and Docker's rules after it, put the jumps right after DSM's chain:

```bash
echo 'placement=after-firewall' | sudo tee /var/packages/ContainerManager/etc/syno_docker_forward_guard.conf
```

The guard reads this file on every check, so the change applies within a few seconds without a restart. To revert, remove the file or set `placement=first`. With the DSM firewall off, there is no `FORWARD_FIREWALL` jump, and the jumps go first either way. Right after Container Manager starts, the jumps are briefly first until the guard moves them.

On some units (seen on a DS220+ with DSM 7.4.1 and the DSM firewall enabled), DSM's own `iptables` doesn't add rules to `FORWARD` itself. It puts them in a `DEFAULT_FORWARD` chain that runs after `FORWARD_FIREWALL`. The guard can't move them from there, so on those units the jumps end up after the DSM firewall, whatever the setting, and the DSM firewall applies to published ports. To see where they are, run `sudo iptables-save -t filter | grep -E '^-A (FORWARD|DEFAULT_FORWARD) '`.

## fuse-overlayfs (volumes on `aufs` without overlay support)

Most Synology setups use the `btrfs` storage driver and don't need this. It's for one case: Docker on the `aufs` storage driver (typically an ext4 volume) on a kernel without the `overlay` module, such as some models on kernel 4.4.x. Docker 24+ removed `aufs`, so there's no usable storage driver; the update script stops and tells you if you're in this situation.

[fuse-overlayfs](https://github.com/containers/fuse-overlayfs) runs as a containerd proxy snapshotter over FUSE, which these kernels do support. It's opt-in:

```bash
sudo ./syno_docker_update.sh --fuse-overlayfs update
```

or on its own, followed by a restart of Container Manager (or a reboot):

```bash
sudo ./install_fuse_overlayfs.sh
```

Things to know before switching:

- Images and containers from the old storage driver won't be visible afterward. Pull images and recreate containers; volumes and bind mounts are kept.
- It starts a separate containerd at boot (`/usr/local/etc/rc.d/containerd-fuse-overlayfs.sh`) and turns off Synology's `updater` tool, which would otherwise switch the driver back to `aufs`.
- The installer refuses to run on any driver other than `aufs`, and does nothing if your kernel supports overlay. If Docker is still on `aufs` after that, an update to Docker 24+ stops before Docker is stopped and tells you to switch to `overlay2`.
- To undo it: `sudo ./install_fuse_overlayfs.sh --uninstall`, then restart Container Manager.

## Testing

Run the mocked regression tests in a disposable Docker container:

```bash
docker build -t synology-docker-tests -f tests/Dockerfile .
docker run --rm -v "$PWD:/workspace:ro" synology-docker-tests
```

Run one focused case by its file name without `.sh` (for example, when changing backup behavior):

```bash
docker run --rm -v "$PWD:/workspace:ro" synology-docker-tests bash tests/run.sh backup_creates_private_archive
```

`tests/run.sh` discovers behavior-named scripts in `tests/cases/`. Each file tests one logical behavior—several assertions may belong to that behavior, and closely related input variations can stay together. Cases start in fresh Bash processes, run independently, and should not depend on order. Pick a case name from `tests/cases/` to run it alone, or run the full suite as above. The source checkout is mounted read-only. `updater_*` cases exercise functions sourced from `syno_docker_update.sh`; `runtime_probe_*` cases exercise the separate, optional `tests/check-dsm-runtime.sh` preflight. Passing a probe case does **not** establish that the updater enforces the same rule. The updater retains its own DSM guard because running the probe is not required before invoking the updater.

**When adding or changing a test, aim for useful feedback and protection of production functionality.** Name the behavior the user relies on, then exercise the production script or function that actually enforces it. Give each logical behavior an independently runnable case in `tests/cases/`—not a file for every assertion, and not one catch-all file for unrelated behaviors. A failure should tell the next contributor which contract broke, while the runner continues reporting other failures. Keep cases human-readable and meaningful: use arrange → act → expect, descriptive names, and assertions that explain the expected behavior. Share bulky setup through a narrow fixture, but leave each case's purpose and expectations visible. Run the focused case and the full suite after a change; if it is unclear whether a case protects the intended production branch, check it with a temporary, targeted regression or mutation. Do not mistake a passing mock for real DSM compatibility.

Name each assertion's contract instead of using an anonymous `[[ ... ]]` check. For example:

```bash
expect_eq 600 "$(stat -c %a "$archive")" 'backup is owner-only'
expect_contains "$output" 'Docker Engine' 'engine update is listed'
expect_file_exists "$archive" 'backup archive exists'
expect_failure 'invalid JSON is rejected' sh "$repo_dir/syno_docker_switch_logger.sh" "$config"
```

`tests/lib/test_env.sh` provides the disposable-image safety guard and named assertions. Narrow shared fixtures under `tests/lib/` set up mocked DSM, Docker inventory, logger, forwarding, kernel-module, and AppArmor environments; each case keeps its own behavior-specific setup and expectations visible. `tests/Dockerfile` supplies a disposable Debian filesystem for fake DSM package paths; Docker inside a case is mocked, not a real Docker daemon under test. Cases covering `syno_docker_update.sh`, `install_fuse_overlayfs.sh`, `install_apparmor_profile.sh`, and `install_iptables_modules.sh` exercise functions or generated artifacts from those root scripts; the runtime probe is tested separately.

The supported test scope is DSM major versions 6 and 7 only. The mocked cases cover version selection, stage/backup/restore failure paths, DSM 6/7 service failures, forwarding edits, module downloads, AppArmor rollback, and container-command rendering. They do not modify a live Docker service or substitute for kernel and package tests on a NAS. The separate CI Bash 4.3 check covers the empty-inventory listing path with that interpreter; it also uses a Docker stub.

**Known production-coverage gaps:** `container_recreate.sh` renders a best-guess command, not a complete or guaranteed reconstruction of a container. The independent recreation cases check inline environment and command quoting, network mode (such as `--network host`), loopback/IPv6 and empty port bindings, read-only mounts, named volumes, tmpfs, restart policy, privileges, devices, and entrypoint against a fake Docker command, including shell-injection data; they do not prove every Docker option or real runtime behavior. Inspect the hint before use; prefer the documented Compose migration for non-trivial containers. `engine_archive_rejects_missing_binaries` checks that an Engine archive missing `docker` or `dockerd` is rejected before Docker is stopped; the updater does not check the rest of a real Engine bundle (`containerd`, `runc`, and so on), and the suite does not either.

### Validation status

- **DSM 7:** an earlier hardening revision was live-tested on DSM 7.4.1 with Docker Engine 29.8.2 and Docker Compose 5.6.0, including kernel-module/AppArmor preparation and `db`-logger recovery workflows. This upstream-aligned revision has not yet been retested on a NAS.
- **DSM 6:** the runtime probe, `logger`, update to Docker 27.5.1, workload, rollback, and `stop`/`start` pass on DSM 6.2.4-25556 Update 8 on a DS918+. **Docker Engine 27.x is the newest DSM 6 can use:** Engine 28+ needs kernel modules, and none are published for DSM 6 kernels, so a 28+ update stops before changing anything. Use `--docker 27.5.1` (or another 27.x release).

Before running the updater on a NAS, check its runtime prerequisites with:

```bash
sh tests/check-dsm-runtime.sh 29
```

Replace `29` with the planned Docker Engine major version. The updater requires `/bin/bash`, `jq`, `curl`, `docker`, `realpath`, `readlink -f`, `mktemp -d`, `diff`, `date`, and GNU-compatible `timeout --foreground`, in addition to standard shell utilities. It also needs DSM's `synopkg` (DSM 7) or `synoservicectl` (DSM 6). For a Docker Engine 28+ target, the probe additionally checks `insmod`, `lsmod`, `iptables`, `sha256sum`, and `/bin/get_key_value`. Kernel modules are downloaded over HTTPS (TLS 1.2) from `synology-kernelmodules` `main` for your kernel and platform, and checked against the `SHA256SUMS` published with them before they are installed; unsupported combinations need manually installed modules. `/bin/sh` may be a different shell; run scripts through their shebangs rather than invoking Bash scripts with `sh`.

The [virtual-dsm project](https://github.com/vdsm/virtual-dsm) can boot selected DSM 7 `.pat` releases, but requires a Linux KVM host; its README says Docker Desktop on macOS is unsupported. Its DSM 6 path has an [open D-Bus stability issue](https://github.com/vdsm/virtual-dsm/issues/1122), so validate DSM 6 on real hardware. The project further restricts Virtual DSM use to official Synology hardware. Use actual NAS hardware for package, service-control, and kernel-module integration testing; keep every test to DSM 6 or DSM 7.

### Manual integration matrix

Run these checks only in a disposable, snapshot-backed environment with the Synology Docker package already installed:

| DSM major | Suggested coverage      | Environment                                     |
| --------- | ----------------------- | ----------------------------------------------- |
| 6         | Latest DSM 6.2.4 update | Real Synology hardware                          |
| 7         | DSM 7.1 and 7.2         | Real hardware or supported Virtual DSM/KVM host |

For each environment, run `sh tests/check-dsm-runtime.sh 29` (using the planned Engine major), record `docker -v` and `docker-compose -v`, start a small representative workload, then run `sudo ./syno_docker_update.sh update`. Verify the service is started, both version commands succeed, and the workload is healthy. Run `sudo ./manual-tests/test_docker_network.sh` before and after the update; every check should pass both times (see [`manual-tests/README.md`](manual-tests/README.md)). Test rollback separately with a named backup and verify the restored versions. Do not treat a successful Virtual DSM run as coverage of physical kernel-module or driver compatibility.

An update stops rather than silently downgrading if release detection fails or an automatic target is older than the installed version. To deliberately downgrade during `update`, specify `--docker VERSION` or `--compose VERSION` together with `--force`; an older offline Docker archive passed to `install PATH` also requires `--force`. Required module and AppArmor preparation is still performed. Backups are written as owner-only files and are never overwritten. On a Synology shared folder, the folder's permissions (ACLs) take precedence over the file's own, so anyone with access to the folder can read a backup there. Run the script from a folder only administrators can access, or specify a path with `--backup /path/to/backup.tgz`. `--stage update` leaves downloads in the printed private directory so you can inspect them or pass them to `install PATH`. If a change fails after the service has stopped, the script reports the backup path and exits nonzero; it does not automatically restart mixed binaries. Diagnose the failure and restore the backup with `sudo ./syno_docker_update.sh --backup /path/to/backup.tgz restore` before retrying.

## Contributing

PRs are **VERY** welcome here. Users like you have contributed many recent updates.

1. Open an [Issue](https://github.com/telnetdoogie-labs/synology-docker/issues) and wait for a maintainer to agree on the approach. You can skip this for a small bug fix.
2. [Fork the repo](https://github.com/telnetdoogie-labs/synology-docker/fork)
3. Make and test your change on real hardware
4. Submit a PR back to this repo, and link the Issue if you opened one.
5. Provide details on what you did, what you've tested it on, and the results of those tests.

Using AI? Follow [AGENTS.md](AGENTS.md): start your issue or PR with its `AI-assisted:` line, read everything before you submit it, and keep to one AI-assisted PR at a time. PRs that no person has read will be closed without review.

## Credits

- Original work by [@markdumay](https://github.com/markdumay)
- Extensive testing by [@mrmuiz](https://github.com/mrmuiz)
- Kernel 5.x runc issue/resolution and additional repo contributions and maintenance by [@ajmarqs](https://github.com/ajmarqs)
- Network‑pain endurance by [@CodeNodeNomad](https://github.com/CodeNodeNomad)
- Awesome IP Forward rules fix and AppArmor update for v29+ by [@Salvora](https://github.com/Salvora)
- AppArmor update / fix by [@Auddis](https://github.com/Auddis)
- fuse-overlayfs support by [@doctorpangloss](https://github.com/doctorpangloss) ([AppMana](https://github.com/AppMana/forks-synology-docker))
- Approach for blocking Container Manager package updates by Dave ([@007revad](https://github.com/007revad)), from `syno_hdd_db.sh` in [Synology_HDD_db](https://github.com/007revad/Synology_HDD_db)

## Special Thanks

- [@ajmarqs](https://github.com/ajmarqs) for repo maintenance and proactive stewardship and co-ownership
- **Marius** @ [MariusHosting](https://mariushosting.com) for linking to the repo from his [August 2026 post](https://mariushosting.com/synology-new-docker-version-24-0-2-1706/)

## Origin

Forked from [https://github.com/markdumay/synology-docker](https://github.com/markdumay/synology-docker)

[synology-docker-last-commit]: https://img.shields.io/github/last-commit/telnetdoogie/synology-docker.svg
[synology-docker-issues]: https://img.shields.io/github/issues/telnetdoogie/synology-docker.svg
[synology-docker-pulls]: https://img.shields.io/github/issues-pr-raw/telnetdoogie/synology-docker.svg
[synology-docker-license]: https://img.shields.io/github/license/telnetdoogie/synology-docker.svg
