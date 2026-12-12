# RawLive: film RAW video on your A6400

A short guide in plain words. Read it once before your first try.

> **This is version V71.3. It has not been tried on a real camera yet.** It passed its computer tests and was reviewed, but nobody has filmed with it so far. Version 1 (V68) is the one that was tried on a camera. Try V71.3 on shots you can film again.

## What it is

RawLive is an add-on for the Sony A6400 that records **RAW video** instead of Sony's normal movie.

- **RAW** means the picture comes straight from the sensor, before Sony's processing. You set the colours, white balance and brightness later, in the Look Lab app. You get much more room to correct the picture than with Sony's 8-bit movie.
- The picture is **2016 pixels wide**, with **11 bits** per pixel.
- It films at **24 frames per second only** (24p).
- It records **sound** from the camera's microphone.
- It is **experimental**: it does not always manage 24 real pictures per second. When it misses one, the app repeats the previous picture. You may see small stutters, mostly when the camera moves.

## What is new since version 1

- **A new picture shape**: 736 lines is new, 1090 is gone (the camera menu holds six choices at most).
- **A "Viseur" (viewfinder) setting**: Pause (default) keeps the version 1 behaviour. Continu (essai) is a trial: it may keep filming through the viewfinder.
- **A small white "RAW"** next to the REC timer, so you know RawLive is recording and not Sony.
- **A small square** right of REC: green if your card is fast enough for the lines you chose, orange if not.
- **A red "RAW : ECHEC / AUCUN FICHIER"** (RAW failed, no file) if a clip writes nothing. The clip is then closed properly.
- **4K is refused at ON**, before RawLive touches anything: "PASSE EN HD 24P / PAS 4K" (switch to HD 24p, not 4K).
- **A stricter camera check** at ON: on any other firmware RawLive refuses and does nothing.
- **Fewer lost pictures after a half-press** of the shutter (on one test clip replayed on a computer: about 40 more real pictures).
- **Sound fixes**: an error on one clip no longer leaves the next clips silent.

## Choose your lines (picture shape)

All pictures are 2016 pixels wide. You choose how tall they are, in "lines". Fewer lines means a wider picture, less data, and smoother video.

| Choice | Shape | Smoothness |
| :--- | :--- | :--- |
| 720 band | very wide strip | smoothest (about 20 real pictures a second) |
| 736 band | very wide strip, a little taller | about the same as 720 (same file size) |
| 844 2.39:1 (default) | wide cinema | about 17 or 18 real pictures a second |
| 858 2.35:1 | wide cinema | a bit less than 844 |
| 1080 1080p | close to 16:9 | needs a fast card, more stutter |
| 1134 full | full height | needs the fastest card, most stutter |

The numbers above were measured with version 1 on a card writing about 40 MB/s. At ON, RawLive tests your card and suggests a choice. During a clip, the small square next to REC turns orange if the card cannot keep up.

## Before you start

- **Your camera**: an A6400 with firmware 2.00, Sony's public update (build 8.2.5.7). On any other version RawLive refuses to start and changes nothing.
- **Movie mode at HD 24p**: set the mode dial to Movie, then MENU -> File Format XAVC S HD and Record Setting -> 24p. 4K, 25p, 30p and higher are refused at ON, before RawLive changes anything.
- **Battery above 50 %.**
- **The card**: use a card only for RAW video, or one whose photos you have already copied. Format it in the camera first. Keep plenty of free space: one minute of RAW is about 2.4 GB.
- **Focus first.** Pressing the shutter halfway during a clip still makes RawLive drop pictures, fewer than in version 1. Focus before you press REC, or use manual focus (MF).
- **Use the rear screen.** Putting your eye to the viewfinder pauses the RAW capture: the picture freezes in the clip until you look at the rear screen again. Sound keeps going. (With Viseur set to Continu, RawLive tries to keep filming in the viewfinder; this is a trial.)
- **Do not use WiFiSync at the same time.** Turn it OFF before turning RawLive ON.

## Important: it lives in the camera's memory only

- RawLive runs only in the camera's working memory (RAM). **Nothing is written to the camera's permanent memory.**
- When the camera restarts, RawLive is gone. **Turn it ON again after every restart.**
- **OFF, or a restart, undoes everything.**
- If the camera ever freezes, take the battery out for 10 seconds and put it back. Nothing is left behind.

## Step by step

1. **Install.** In the Look Lab app, open the **Mods** tab and choose **RawLive**. The app shows a memory warning; read it and confirm. (Mod Loader must already be installed on the camera, as for every mod.)
2. **Turn it ON.** On the camera: MENU -> Mods -> RawLive -> ON. RawLive checks the camera, tests the card and shows "RawLive pret" (ready) with the card result.
3. **Choose your settings** in the same menu, under RawLive:
   - **Trigger**: the button that starts RAW. REC (default), C1 or C2. With C1 or C2, the REC button keeps filming Sony's normal movie.
   - **Geometry**: the lines (see the table above).
   - **Max clip**: 30 s, 2 min, or until the card is full.
   - **Affichage** (display), **Son** (sound), **Bip** (beep): On or Off.
   - **Viseur** (viewfinder): Pause (default) or Continu (essai), the trial that may keep filming in the viewfinder.
4. **Close the menu** and frame your shot on the rear screen. Focus.
5. **Film.** Press your trigger button. You hear a beep and see a red **REC** with a timer, like Sony's screen, plus a small white **RAW** and a small square. Press the button again to stop: another beep.
6. **When you are done**, turn RawLive OFF (MENU -> Mods -> RawLive -> OFF) or switch the camera off.

### What the screen and beeps mean

- **One beep, red REC and a white RAW**: RAW is recording.
- **Small square next to REC**: green, the card keeps up; orange, it is too slow for these lines (choose fewer lines next time).
- **Beep and REC gone**: the clip is closed on the card.
- **"PAUSE"** or a message about the screen: you used the viewfinder; RAW is paused, sound goes on.
- **A message instead of REC**: RAW did not start. See "Troubleshooting" below.
- **Red "RAW : ECHEC / AUCUN FICHIER"**: the clip was writing nothing, so RawLive stopped it and closed it properly.

## Get your clips on the phone or computer

- **Best: a USB card reader.** Take the card out, put it in a USB-C card reader on the phone (or in the computer). A 40-second clip copies in about 30 to 60 seconds.
- **WiFiSync** also shows RAW clips, but it is slow: several minutes per clip.
- In Look Lab: **Gallery -> RAW video -> Choose the SD card**. Pick the top of the card (where you see DCIM and RAWLIVE). Your clips appear, newest first. Tap a clip, then **Get it**.

## Export in Look Lab

Tap **Develop** to set exposure, white balance and lens corrections, then **Export**. Sound is added to the video automatically.

| Format | Pick it when |
| :--- | :--- |
| **HEVC 10 bits** (.mp4) | You want to watch or share. Plays everywhere. The default. |
| **ProRes (FFmpeg)** (.mov) | You will edit on a computer. |
| **ProRes 4444** (.mov) | You will do heavy colour grading. Bigger files. |
| **DNG sequence** | You want the full RAW in DaVinci Resolve. One file per picture. |

The clip screen shows **Real views** (the share of real pictures) and the **longest still** (the longest time one picture was held). Under **Frame fill**, choose how the missing pictures are filled:

| Frame fill | Pick it when |
| :--- | :--- |
| **Repeat** (default) | Most of the time. The last real picture is held until the next one: the speed is right, the sound stays in sync, every picture is real. |
| **Blend** | You prefer smoother motion. Held pictures become cross-fades between real ones: those frames are made up, not real pictures. |
| **Variable frame rate** | You want only real pictures, each at its own time (HEVC only). Not checked on a real phone yet: check the file plays in your editor. |

A DNG sequence keeps every 24p frame and lists the repeated ones in its `_frames.csv` file.

## Files on the card (in short)

- Each clip is a folder: `RAWLIVE/C0001`, `RAWLIVE/C0002`, and so on.
- Inside, `F0000000.RLF`, `F0000001.RLF`... hold the RAW pictures, a few per file.
- `AUDIO.PCM` is the sound and `AUDIO.RLA` keeps it in sync with the pictures.
- Copy the whole clip folder, never single files.

## Troubleshooting

The camera's messages are in French in this version. Here is what they mean.

| You see | What it means | What to do |
| :--- | :--- | :--- |
| No RAWLIVE folder, or no new clip | RawLive was not ON, or the trigger is set to another button. | MENU -> Mods -> RawLive: check it is ON and check Trigger. |
| Sony recorded its normal movie instead | Your trigger is C1 or C2, or RawLive was OFF. | Press the button chosen in Trigger. |
| "passe en 24p" | The camera is not in 24p. | MENU -> Record Setting -> 24p, then RawLive OFF and ON. |
| "PASSE EN HD 24P / PAS 4K" | The camera is in 4K (or not in HD). RawLive did nothing. | Set File Format to XAVC S HD and 24p, then RawLive OFF and ON. |
| "RAW : ECHEC / AUCUN FICHIER" | A clip was writing nothing. RawLive stopped it and closed it properly. | Check the card (free space, speed), try fewer lines. If it happens again, turn RawLive OFF and ON. |
| "Sony filme..." | Sony's own movie is running. | Stop Sony's movie first, then press your RAW trigger. |
| "firmware non reconnu" | Not firmware 2.00 build 8.2.5.7. | RawLive cannot run on this camera. Nothing was changed. |
| "carte pleine" | The card is full (or its free space cannot be read). | Copy your clips, format the card, OFF and ON. |
| "Carte lente" / "Carte trop lente", or an orange square | The card is slow. | Choose fewer lines (844, 736 or 720), or use a faster card. |
| "ecran change" / "viseur" | You used the viewfinder. | Use the rear screen; capture resumes on its own. |
| The video stutters | Pictures were missed (card speed, focusing, a slow write). | Choose 720, 736 or 844 lines, focus before REC, use a fresh fast card, keep shots slow. |
| No sound in the export | Son was set to Off, or the sound files were not copied. | Set Son to On; copy the whole clip folder. |
| "eteins la camera et retire la batterie" or the camera froze | Something went wrong inside the camera. | Do not take a photo. Switch off and take the battery out for 10 seconds. Nothing permanent was changed. Turn RawLive ON again if you want to retry. |

## Honest limits

- **This version has not been tried on a real camera yet.** Its changes passed computer tests only.
- It is not a true 24p RAW camera yet: expect 16 to 27 % repeated pictures at 720 or 844 lines, more with more lines (measured with version 1).
- The picture is 2016 pixels wide: great for colour, but not sharper than Sony's 1080p.
- You cannot play the clips back in the camera.
- Version 1 was tried on one camera, on short clips (under about 40 seconds). Long clips, heat and other cards are not tested yet.
