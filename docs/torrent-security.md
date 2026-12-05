# Torrents and your security

[← Back to docs index](README.md)

A torrent comes from other people's computers, not from one website. That changes what you can trust and what others can see. This page says plainly what LDM does and what it doesn't. The switches it mentions are in **Tasks → Torrent settings...**.

## What other people can see

- **Your IP address.** Everyone sharing the same torrent sees it, as do its trackers and the DHT (the network peers use to find each other). That's how BitTorrent works, and no setting in LDM changes it. To hide your address, use a VPN on your whole computer.
- **What you download, on your local network.** LDM tells other computers on your network which torrents it has, so they can share faster. On public Wi-Fi, turn off **Find peers on the local network**.
- **That you use LDM.** Peers see the name "libredownloadmanager" and its major version, not the exact build.

LDM's torrents don't use **encryption** (sometimes called "protocol encryption"). That kind of encryption only hides the traffic from simple filters. It never hides who you are, so LDM doesn't claim to offer it. Some peers that require it won't connect.

## What reaches your computer

LDM starts its torrent engine the first time a torrent needs it. With **Stop the torrent engine when no torrent is running** on (the default), it stops again a minute after no torrent is running or sharing. While it runs, other peers can connect to LDM, over TCP and over uTP (UDP) on the same port, and LDM asks your router to forward its port (UPnP). Windows may ask whether to allow LDM through the firewall: allow it on private networks only.

This is the only part of LDM that waits for connections from outside. Downloads, LDM's DNS choice (Options → Connection → DNS), its updates and its helpers only connect out, so they never need a firewall exception; the browser extension and the automation API reach LDM on this computer only (127.0.0.1).

In Torrent settings you can turn off **Accept incoming connections**, **Map the port on the router (UPnP)** and **Connect over uTP too (UDP)**, or the DHT. Downloads still work, sometimes more slowly. With the **Port** box empty, LDM picks a port the first time and keeps it (another one if a program has taken it since), so firewall and router rules keep working; a port typed there is always the one used. These changes apply the next time the engine starts, so when no torrent is running.

The torrent engine is written in Rust, which rules out many memory bugs, and LDM checks every piece against the torrent's fingerprint, so a peer can't slip in altered data. LDM keeps the engine up to date with the fixes its authors publish.

## Trackers

A torrent names the trackers LDM asks for peers. LDM doesn't contact a tracker on your own computer or your local network (`127.0.0.1`, `192.168.…`, `localhost` and the like), so a torrent can't make LDM send requests into the network it sits in. **Add trackers...** follows the same rule: it refuses such an address and tells you why, rather than keeping one that would never be asked.

A `.torrent` file fetched from a web address goes through the same checks as one opened from disk, and LDM reads at most 10 MB of it.

## Peers

Trackers, the DHT and other peers tell LDM where a torrent's peers are. LDM follows the same rule for them as for trackers: it only connects to a peer on the internet. An address on your own computer or your local network is left alone, whoever names it, so a list of peers can't point LDM at your router or another device at home.

Peers on your local network are still found: with **Find peers on the local network** on, each one announces itself there, and LDM connects to those.

## Blocking addresses

**Block the addresses in this list** takes the address of a public IP blocklist, in the P2P (PeerGuardian) or eMule `.dat` format, plain or gzipped. LDM downloads it with its own downloader (your Proxy / Socks settings apply), checks it, and fetches it again every 7 days. Peers in it are refused. A list LDM can't read is left out, and the last good one stays. The engine reads the list when it starts.

## A public tracker list

**Add the trackers of this public list to public torrents** (off by default) fetches a list of public trackers with LDM's own downloader, once a day (an hour later when a fetch failed): your Proxy / Socks settings and your network adapter apply, and while the adapter's kill switch holds downloads, the list isn't fetched either. Every tracker on it is checked like a torrent's own: none on your computer or your local network is ever asked. Those trackers then see that you have your public torrents, those already in your list too, as any tracker of a torrent does. A private torrent never gets them, a list LDM can't read leaves the last good one in place, and turning the switch off doesn't take away the trackers already added.

**Tasks → Torrent settings... → Own trackers...** follows the same rules: every address is checked so none on your computer or local network is contacted, and private torrents never get them.

## Files from a torrent

- LDM refuses a torrent with file names your system can't write safely, says which name, and writes nothing.
- LDM never writes into a file that's already there without asking.
- Files from torrents are marked as **downloaded from the internet**, like a browser's downloads. Windows SmartScreen checks a program before it first runs, and Office opens documents in Protected View. On a Mac, Gatekeeper checks apps. **Options → Save to → Mark downloaded files as coming from the internet** turns it off, and so does Windows' policy **Do not preserve zone information in file attachments**.
- A torrent can contain anything, and anyone can make one. Only open programs from people you trust, and scan them if in doubt.

## Proxies

LDM's Proxy / Socks settings are for web and FTP downloads. Torrents can use a SOCKS5 one too: choose **Manual proxy/socks configuration** with **Type** **SOCKS5** in **Options → Proxy / Socks** and turn on **Use the proxy** in Torrent settings. The proxy covers connections to peers and web trackers only, so with it LDM turns off the DHT, local peer discovery, incoming connections, uTP and UDP trackers; it opens no UDP socket toward the network at all. If the proxy is gone from Proxy / Socks while that switch is on, torrents don't start rather than go around it.

To route *everything* through another network, use a VPN for the whole computer.

## A network adapter

**Options → Proxy / Socks → Network adapter** holds LDM's connections to one adapter, usually a VPN's ([Options](options.md#proxy--socks)). The torrent engine binds every socket to it: peers (TCP, uTP, and through a SOCKS proxy), HTTP and UDP trackers, the DHT and the listening port. On Linux and macOS it binds the adapter itself. On Windows it binds the adapter's address (its IPv4 one when it has one), and Windows sends a packet only through the adapter that has its source address. UPnP and local peer discovery are turned off then, because they talk to the local network rather than through the adapter.

It works as a kill switch. When the adapter disconnects, running torrents stop with "… is not connected; it goes on when it is back", and they start again through the adapter when it is. Until LDM notices (within a second), the engine's sockets are still bound to an address that is gone, so nothing can leave another way. A torrent added while the adapter isn't connected doesn't start, and says why. Tracker names are still looked up by the system's DNS.

## Reporting a problem

Found a security issue? Please report it privately on GitHub (**Security → Report a vulnerability**, see [SECURITY.md](https://github.com/anefzaoui/libredownloadmanager/blob/main/SECURITY.md)) rather than in a public issue.

## Next steps

- [Torrents →](torrents.md)
- [Back to the docs index →](README.md)

