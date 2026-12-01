# WSL configuration

Keep backups of the current files and copy the templates manually after adapting them to the
machine.

| Source       | Destination                               | Scope                   |
| ------------ | ----------------------------------------- | ----------------------- |
| `.wslconfig` | `%UserProfile%\.wslconfig` on Windows     | All WSL 2 distributions |
| `wsl.conf`   | `/etc/wsl.conf` in the Linux distribution | That distribution       |

Review the processor, memory, swap file path and VHD size for the Windows host. Set the default user
to an existing Linux account and choose the distro hostname. The distribution config enables
systemd, disables automatic Windows drive mounts and keeps Windows executables out of the default
Linux `PATH`. Windows process interoperability remains enabled.

Save work in all running distributions and run `wsl --shutdown` from Windows. Reopen the distro and
check `id -un`, `hostname`, `ps -p 1 -o comm=`, and `free -h`. To roll back, restore the backups and
restart WSL again. See Microsoft's
[WSL configuration reference](https://learn.microsoft.com/en-us/windows/wsl/wsl-config).
