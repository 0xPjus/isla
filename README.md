<p align="center"><img src="docs/hero.webp" width="100%" alt="Your music lives up here. Isla, a black pill at the top of a Mac's screen, opens into a player with lyrics, skips to the next song, turns the volume up, moves the music to another speaker, holds a dropped file, starts a 25 minute timer and says hello to a pair of AirPods."></p>

<p align="center"><a href="https://github.com/0xPjus/isla/releases/latest/download/Isla.dmg"><img src="docs/download.webp" width="380" alt="Download Isla"></a></p>

<h3 align="center">100% vibecoded with Claude</h3>

<p align="center">Free and open source, for macOS 14.4 or newer, on Apple silicon and Intel.</p>

**Isla** is a small black pill at the top of your Mac's screen that shows the song playing. Rest the pointer on it and it opens: controls, lyrics, volume, a shelf for your files and a timer. It works with whatever your Mac is playing: Spotify, Apple Music, a video in your browser, podcasts or your own files.

I come up with the ideas, try things out and say what should change. Claude, Anthropic's AI, writes all of the code. I'm telling you up front so you know what you're installing, and all of the code is here if you want to look.

<p align="center"><img src="docs/lyrics.webp" width="100%" alt="You've been singing it wrong. The open island with a song, its controls and two lines of synced lyrics."></p>

Skip, drag through the song, or just read along: the **lyrics are synced**. Swipe on the island with two fingers for the next or the previous song.

<p align="center">
<img src="docs/sound.webp" width="49%" alt="Louder. Softer. Other room. The open island with a volume slider at 50% and the pointer on the Living Room speaker.">
<img src="docs/timer.webp" width="49%" alt="25 more minutes. The small island with a song and a timer at 24:59.">
</p>

One slider for the **volume**, one click to move the music to your AirPods or a speaker. The **timer** counts down next to the song and can pause the music when it ends.

<p align="center"><img src="docs/shelf.webp" width="100%" alt="Drop it. Grab it later. The island holding four files, with buttons for AirDrop and Clear, and a picture being dragged out of it."></p>

The **shelf** keeps the files you drop on the island until you drag them out, wherever you need them. Or send them with AirDrop.

<p align="center">
<img src="docs/airpods.webp" width="49%" alt="96% left. 94% right. The island showing AirPods that just connected: left 96, right 94, case 71.">
<img src="docs/yourmusic.webp" width="49%" alt="One song. 31 times. One week. The Your Music page with a chart of listening time by day and the top songs, the first one with 31 plays.">
</p>

See what's left in your **AirPods** when they connect, and when your Mac charges or runs low. **Your Music** shows how long you listen, your top songs and your top artists, from any player. It's saved only on your Mac.

<p align="center"><img src="docs/nocover.webp" width="100%" alt="No cover? It dresses up. Looks for songs without a cover, hanging on a clothes rail: a cassette, a letter, a record, colors, music bars and a note."></p>

**No cover?** Isla looks for the real one first. If nobody has it, pick one of seven looks, with a color for each song.

<p align="center">
<img src="docs/shapes.webp" width="49%" alt="Pill or notch. The small island as a floating pill, and as a notch attached to the top of the screen.">
<img src="docs/features.webp" width="49%" alt="Too much? Switch it off. The Features page, with a switch for each extra.">
</p>

Let it **float, or be a notch**: drawn like a MacBook's, or wrapped around the real one. **Every extra has its own switch**, and Keep It Simple turns them all off at once.

<p align="center"><img src="docs/lock.webp" width="100%" alt="Locked. Still playing. A padlock with a Mac's lock screen as its body, showing the cover, the song and its controls."></p>

The player is on your **lock screen** too, under the clock. Three looks, in the size you like.

## Install

<img src="docs/icon.webp" width="96" align="right" alt="Isla's icon">

1. [**Download Isla**](https://github.com/0xPjus/isla/releases/latest/download/Isla.dmg), open the file and drag Isla into Applications.
2. Open Isla. The first time, macOS says it couldn't check the app, because I don't have a paid Apple developer account. Press **Done**, not Move to Trash.
3. Open **System Settings > Privacy & Security**, scroll down until you see Isla and press **Open Anyway**. You only do this once.
4. Play a song. Right-click the island for the timer, Settings and Quit.

It needs macOS 14.4 or newer. There's no account, no ads, no tracking and no server of mine.

<details>
<summary><b>More things it does</b></summary>
<br>

- Music bars that follow the song's beat, or the real sound
- Live lyrics under the small island
- A quick look at every new song when it starts
- Files named "Artist - Song" show up as a proper song and artist
- Keyboard shortcuts that work in any app, off until you turn them on
- It gets narrower in apps with long menus, so it doesn't cover them

</details>

<details>
<summary><b>Privacy: what it looks up, and what macOS may ask</b></summary>
<br>

Isla only looks things up by song and artist, and you can switch each one off:

| What | Where it asks | Turn it off in Settings |
| --- | --- | --- |
| Lyrics | [LRCLIB](https://lrclib.net) | Music & Lyrics: both lyrics switches |
| The song's beat, for the bars | Deezer | Music Bars: A simple animation |
| Missing covers | Deezer and Apple | Music & Lyrics: Find missing covers |

Isla needs no permission to start. macOS may ask later for:

- **Bluetooth**, to read the battery of your AirPods when they connect
- **System Audio Recording**, only if you choose "The real sound" for the bars. Nothing is recorded or saved
- **Control of Spotify or Music**, only if you choose to read music from those two, or if the usual way stops working

</details>

<details>
<summary><b>How do I know the download is what's in this repo?</b></summary>
<br>

GitHub builds every download from the code on this page, and you can [read each build](https://github.com/0xPjus/isla/actions). To check your copy with [GitHub's command line tool](https://cli.github.com):

```sh
gh attestation verify ~/Downloads/Isla.dmg --repo 0xPjus/isla
```

</details>

<details>
<summary><b>Could a macOS update break it?</b></summary>
<br>

Yes, parts of it. macOS has no official way to read what's playing in other apps, or to draw on the lock screen. Isla uses private parts of macOS for both, so a macOS update could break them until Isla is updated.

</details>

<details>
<summary><b>How to remove it</b></summary>
<br>

Right-click Isla, choose Quit and move it from Applications to the Trash. Its data is in `~/Library/Application Support/Isla` and `~/Library/Caches/io.github.0xpjus.Isla`.

</details>

<details>
<summary><b>Build it yourself</b></summary>
<br>

You need Xcode 26 or newer. An app you build yourself opens right away, without the Open Anyway step.

```sh
git clone https://github.com/0xPjus/isla.git
cd isla
./build.sh install
```

</details>

<br>

Found a bug or have an idea? [Open an issue](https://github.com/0xPjus/isla/issues).

More apps like this: [Volt](https://github.com/0xPjus/volt), [Refill](https://github.com/0xPjus/refill) and [Rotation](https://github.com/0xPjus/rotation).

Thanks to [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter) by Jonas van den Berg, which reads what's playing, and to [SkyLightWindow](https://github.com/Lakr233/SkyLightWindow) by Lakr Aream, which the lock screen part follows. Their licenses are in [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).

The songs, artists, covers and lyrics in these pictures are made up. [MIT License](LICENSE). Isla isn't made by or affiliated with Apple, Spotify, Deezer or Anthropic.
