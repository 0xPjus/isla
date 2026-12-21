<div align="center">

<img src="docs/icon.webp" width="112" alt="Isla's icon">

<h1>Isla</h1>

<p><b>A music island for the top of your Mac's screen.</b><br>
Controls, lyrics, a file shelf, a timer and a lock screen player, all in one small black pill.</p>

<p><a href="https://github.com/0xPjus/isla/releases/latest/download/Isla.dmg"><img src="docs/download.webp" width="347" alt="Download Isla for macOS 14.4 or newer"></a></p>

<p>
<img src="docs/vibecoded.webp" height="34" alt="Vibecoded with Claude">
<img src="docs/free.webp" height="34" alt="Free and open source">
<img src="docs/mac.webp" height="34" alt="Works on Apple silicon and Intel">
</p>

<img src="docs/hero.webp" width="100%" alt="Isla on a Mac: it opens into a player with lyrics, changes the volume and the speaker, takes a dropped file, starts a timer and shows the battery of AirPods">

</div>

> [!NOTE]
> **Isla is 100% vibecoded with Claude.** I come up with the ideas, try things out and say what should change. Claude, Anthropic's AI, writes all of the code. I'm telling you up front so you know what you're installing, and all of the code is here if you want to look.

## What it does

<table>
<tr>
<td width="50%" valign="top"><img src="docs/lyrics.webp" alt="The open island with a song, its controls and two lines of lyrics"><br><b>Controls and synced lyrics</b><br>Rest the pointer on the island and it opens. Skip, drag through the song or just read along.</td>
<td width="50%" valign="top"><img src="docs/sound.webp" alt="A volume slider with buttons for the MacBook, AirPods and a speaker"><br><b>Volume and outputs</b><br>A slider, and one click to move the music to your AirPods or a speaker.</td>
</tr>
<tr>
<td valign="top"><img src="docs/shelf.webp" alt="The island holding four files, with buttons for AirDrop and Clear"><br><b>A shelf for your files</b><br>Drop files on the island and drag them out later, wherever you need them. Or send them with AirDrop.</td>
<td valign="top"><img src="docs/timer.webp" alt="Timer buttons from 5 to 60 minutes under the song"><br><b>A timer</b><br>It counts down next to the song and can pause the music when it ends.</td>
</tr>
<tr>
<td valign="top"><img src="docs/lock.webp" alt="Three lock screens: big artwork, artwork with a card, and a small card"><br><b>Your lock screen too</b><br>Three looks for the player under the clock, in the size you like.</td>
<td valign="top"><img src="docs/alerts.webp" alt="Alerts for AirPods connecting, charging and a low battery"><br><b>AirPods and battery</b><br>See what's left in your AirPods when they connect, and when your Mac charges or runs low.</td>
</tr>
<tr>
<td valign="top"><img src="docs/yourmusic.webp" alt="A bar chart of listening time by day, with the top songs under it"><br><b>Your Music</b><br>How long you listen, your top songs and your top artists, from any player. Saved only on your Mac.</td>
<td valign="top"><img src="docs/styles.webp" alt="Six looks: a record, a cassette, colors, bars, a letter and a note"><br><b>Songs without a cover</b><br>Isla looks for the real one. If nobody has it, pick one of seven looks, with a color for each song.</td>
</tr>
<tr>
<td valign="top"><img src="docs/shapes.webp" alt="A floating pill, and a notch drawn at the top of the screen"><br><b>A pill or a notch</b><br>Floating, drawn like a MacBook's notch, or wrapped around the real one.</td>
<td valign="top"><img src="docs/features.webp" alt="The Features page, with a switch for each extra"><br><b>As much or as little as you want</b><br>Every extra has its own switch. Keep It Simple turns them all off at once.</td>
</tr>
</table>

There's more in there:

- Works with whatever your Mac is playing: Spotify, Apple Music, a video in your browser, podcasts or your own files
- Swipe on it with two fingers for the next or the previous song
- Music bars that follow the song's beat, or the real sound
- Live lyrics under the small island
- Files named "Artist - Song" show up as a proper song and artist
- Keyboard shortcuts that work in any app, off until you turn them on
- It gets narrower in apps with long menus, so it doesn't cover them

## Install

1. [**Download Isla**](https://github.com/0xPjus/isla/releases/latest/download/Isla.dmg), open the file and drag Isla into Applications.
2. Open Isla. The first time, macOS says it couldn't check the app, because I don't have a paid Apple developer account. Press **Done**, not Move to Trash.
3. Open **System Settings > Privacy & Security**, scroll down until you see Isla and press **Open Anyway**. You only do this once.
4. Play a song. Right-click the island for the timer, Settings and Quit.

It needs macOS 14.4 or newer.

<details>
<summary><b>How do I know the download is what's in this repo?</b></summary>
<br>

GitHub builds every download from the code on this page, and you can [read each build](https://github.com/0xPjus/isla/actions). To check your copy with [GitHub's command line tool](https://cli.github.com):

```sh
gh attestation verify ~/Downloads/Isla.dmg --repo 0xPjus/isla
```

</details>

## Privacy

There's no account, no ads, no tracking and no server of mine. Isla only looks things up by song and artist, and you can switch each one off:

| What | Where it asks | Turn it off in Settings |
| --- | --- | --- |
| Lyrics | [LRCLIB](https://lrclib.net) | Music & Lyrics: both lyrics switches |
| The song's beat, for the bars | Deezer | Music Bars: A simple animation |
| Missing covers | Deezer and Apple | Music & Lyrics: Find missing covers |

Isla needs no permission to start. macOS may ask later for:

- **Bluetooth**, to read the battery of your AirPods when they connect
- **System Audio Recording**, only if you choose "The real sound" for the bars. Nothing is recorded or saved
- **Control of Spotify or Music**, only if you choose to read music from those two, or if the usual way stops working

## Good to know

- macOS has no official way to read what's playing in other apps, or to draw on the lock screen. Isla uses private parts of macOS for both, so a macOS update could break them until Isla is updated.
- The songs, artists, covers and lyrics in these pictures are made up.
- To remove Isla, right-click it, choose Quit and move it from Applications to the Trash. Its data is in `~/Library/Application Support/Isla` and `~/Library/Caches/io.github.0xpjus.Isla`.

Found a bug or have an idea? [Open an issue](https://github.com/0xPjus/isla/issues).

## Build it yourself

You need Xcode 26 or newer. An app you build yourself opens right away, without the Open Anyway step.

```sh
git clone https://github.com/0xPjus/isla.git
cd isla
./build.sh install
```

## Thanks

[mediaremote-adapter](https://github.com/ungive/mediaremote-adapter) by Jonas van den Berg reads what's playing, and the lock screen part follows [SkyLightWindow](https://github.com/Lakr233/SkyLightWindow) by Lakr Aream. Their licenses are in [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).

[MIT License](LICENSE). Isla isn't made by or affiliated with Apple, Spotify, Deezer or Anthropic.

More apps like this: [Volt](https://github.com/0xPjus/volt), [Refill](https://github.com/0xPjus/refill) and [Rotation](https://github.com/0xPjus/rotation).
