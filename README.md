# Stats

Stats is a macOS menu bar app. It shows CPU use and network throughput, and keeps the last few minutes so a spike is still visible after it passes.

The menu bar shows a 3-second average. Each menu keeps a 30-second graph and a peak from the last 5 minutes. One of the two items can be hidden, and the other stays. Compact puts both readings in one menu bar item.

## CPU

![CPU menu, with the recent percentage, a five-minute peak, and a 30-second graph](docs/screenshots/cpu-menu.png)

## Network

![Network menu, with throughput, outside addresses, and upload and download graphs](docs/screenshots/network-menu.png)

The addresses in that screenshot are examples. A click on the address under the pointer copies it.

## Updates

**Check for Updates…** is in both menus. Stats uses [Sparkle](https://sparkle-project.org) to download a newer build, ask before installing, and relaunch.

## Requirements

macOS 14 or later, on Apple silicon.

Open `Stats.xcodeproj` and run the Stats scheme.

## License

[MIT](LICENSE)
