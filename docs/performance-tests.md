# Expressive performance checks

## v2.3.0 release checks

Run `blood check`, `blood test`, `blood test --engine native` and `blood build` from `bloodrave`. The [validation log](../bloodrave/native/VALIDATION.md) includes native probe commands. Earlier comparison videos below are local development artifacts.

- In Guided, tap unrelated buttons every beat and confirm the next prompt still arrives. Answer it, switch devices, then let the beat disappear.
- In Conductor, release A before RT. Release X or Y while easing RT from the target over 100 ms. Full LT must cut to black and the phrase should continue after you ease off.
- Zoom with slight sideways pressure, then roll deliberately. Click and release L3 with both sticks deflected. Recenter each independently and check that only that stick resumes.
- Hold RT in Jelly and compare pacing with Tunnel. Check a recording for clean output without prompts.

## X lighting · 88395ed9

Play the silent 60 Hz comparisons in `bloodrave/.blood/previews/tactile/x-light/`. Use `x-quiet.mp4` for Jungle at 0.40× and `x-loud.mp4` for Club at 2.20×. The left side plays hands free and the right plays X with identical camera and sound inputs. Each view is 960×540. The overlay is off.

Watch Jelly’s bell and tendrils at 0 s, the light grazing Tunnel ribs at 5.5 s and Laser particles crossing short beams at 11 s. In each shot, look for the single tap at +0.50 s, the hold from +1.50 to +3.50 s and three quick taps from +4.50 s. Try the same timing with X on the pad or S on the keyboard. The first trail should still be moving as the next one lights up.

## Earlier X trails · 7e773777

The two silent 60 Hz clips under `bloodrave/.blood/previews/tactile/x-flow/` use the same stage inputs and camera on both sides. No labels or controller overlays enter the image.

- **Start with `x-off-on.mp4`**. The left side plays hands free, the right plays X. Watch the moving bell and tendrils in dark Jelly, then the Tunnel walls at 5.5 s. This close-up crops each side to the central 620×540 pixels of a 960×540 render.
- **Open `x-old-new.mp4`** to compare the playtested `664754a1` on the left with the pearly trails in `7e773777` on the right. The Tunnel, Jelly and Laser sections begin at 0, 11 and 22 seconds. Each runs for 5.5 seconds at 0.40×, then 5.5 at 2.20×.
- At 0.50 s in each segment the entire tap fits between two polls. Hold from 1.50 to 3.50 s. Look for a gradual taper after release. Strike again at 4.50, 4.68 and 4.87 s. Each strike should add a short wake without resetting the ones in flight. Check the clear space in the middle and whether you can still follow each main shape.

On the pad try the same X sequence while steering. On the keyboard use S. Hold full LT through a strike. Release LT, change worlds and cancel a held X by disconnecting. Check for a black frame at full LT, a clean return, no stale bursts and no uninvited vibration on reconnect.

## Earlier four-button prototype

Play the earlier `664754a1` comparison `bloodrave/.blood/previews/tactile/four-voices-v2.mp4` locally. Its X quadrant predates the new trails. Keep the diamond hidden. The four quadrants show A and B above X and Y. At 0, 11 and 22 seconds the world changes to Tunnel, Jelly and Laser respectively. Each world runs for 5.5 seconds at 0.40× and 5.5 seconds at 2.20× with a loud build. The same programmed inputs run at 60 Hz in each quadrant. Look for a tap at 0.50 s, a hold from 1.50 to 3.50 s and repeated strikes at frames 270, 281 and 292 of each segment. Compare the two inward folds, warm crest, cool spray and temporary reflective color.

Compare A against the first prototype in `four-voices.mp4`. Look for the same tap, timing and release, with a more visible waist during the hold. In `seqA0.png` and `seqA7.png`, each hands-off row sits immediately above its matched A row. Open practice and hold B for 50 frames at 60 Hz. Skip with D-pad right. Keep B down for eight more frames. It must stay quiet until you release and press again. Repeat with X, Y and the keyboard D, S and A keys.

On a controller, tap View to resume Auto and Menu to clear FX. Hold either for 450 ms, then use a shortcut while still holding. Check for a single response and no solo action on release. Repeat with a shorter hold. Release Menu before using settings. Toggle each feedback option, try Invert once, start practice and switch Assist. Repeat after disconnecting with A, X and a center button down. Check that the stage and recording stay clean. Record real controller feel and TV response separately from the M4 simulations.

## Expressive Performance baseline

The frozen v2.2.0 reference passed 38 tests with both the native and default runners. The explicit VM lane refused four long fixtures on both revisions at its 64 MiB byte cap. See the [validation log](../bloodrave/native/VALIDATION.md) for the exact diagnostics and separate results. The additional rested-impact fixture passed on the native reference build. A tap exports 1.00, a charged release 1.60, and repeating either costs nothing in that version. Its Metal SHA-256 starts with `8144e559`.

## Input scripts

Drive `apply_input` then `step` with a 40-sample beat. Test 100, 120, 128 and 140 BPM plus an unlocked clock with a 500 ms fallback. Use `blood test --engine native -k performance` in `bloodrave`.

1. Rotate Space, stage, A, Guide and the panel through a shared sequence. Check the press frame, final release frame, next frame, and one echo. A shorter-than-frame press has both edges. Release overlapping holds in reverse order. Disconnect mid-gesture and reconnect while held.
2. Release at phase zero, across wrap, at halfway and at one quarter. Test 40 ms either side, the midpoint of the taper and the 90 ms or 20% outer limit. Change tempo during a hold. Remove lock while prediction is still positive.
3. Starting fresh, tap eight times every ten samples. Expect strength 1.00 then 0.91, 0.82, 0.73, 0.64 and 0.63 thereafter. Tap every 40 samples on a fresh instance and expect 16 full-strength taps. Both spend and recovery per beat use 0.30 so regular quarter notes stay strong. Deplete the reserve and hold or wait 160 samples. A full hold restores 1.60. Automatic hits and cancelled holds cost nothing.
4. Start a hold, squeeze LT to 0.8 and ease it open at release. Repeat with RT at 0.8 through release. Repeat with a single palette change halfway through. Stack all three with a world transition. Verify one impact and one palette advance. Cancel and repeat with blackout.
5. Run the lesson with a controller, then keyboard and trigger demos. Skip, repeat, switch devices, exit while held and replay. Check deferral and dismissal of the first-run invitation, latched blackout, source restoration and all four assist modes. Ignore a suggested press, improvise and drop lock. Check scheduled crossings to within one rendered frame at 60 Hz.
6. Hold LT fully down with A and RT, then skip, repeat, exit or change focus. Repeat at 60% LT. Watch the dimmer through the event and for twelve frames afterward. Releasing A must leave the reserve untouched. Ease LT to 40% without passing through zero. Interrupt a demo and a pending Reveal and verify neither advances. Disconnect during Space, release the old hold, then continue from the same step with a fresh keyboard tap. Reconnect with controls held and check that each needs neutral before reuse.
7. Run `blood test --engine native -k practice -k assist`. Check the name of the completed action above the next instruction for about 1.2 s. Miss LT, RT and the palette change one at a time. Skip, lose lock, change modes, enter blackout and interrupt practice. No previous result should reappear.
8. At each tempo, schedule a tap and a hold. Try 0, ±39, ±40, ±41, ±159, ±160 and ±161 ms against each target. A tap pressed before the line and released on it should register on the line. Within 40 ms the status is on beat. From there through 160 ms it gives a directional hint. Farther away there is no timing judgment. A shortened hold can still prompt the player to follow the bar. Start a hold 130–147 ms late and release on the original diamond. Repeat with RT absent at release and verify the missing modifier takes priority.
9. With the pad already connected, cycle to Guided with J. Press A just before the first line and release on it. Try a tap with both edges in one poll. Repeat in Conductor with a full hold. Reverse the handoff by choosing Performance Assist in controller settings, then playing on Space. Check that button labels update, the targets remain fixed and the keyboard hold keeps the release diamond without RT. Press P during an A hold and check that the RT lane remains visible.

## Matched renders

Use the same audio, initial particles, camera, world, mood, palette and energy on both sides. Compare eight frames before and eight from release. Report luminance, absolute per-frame RGB motion and the tail separately. Count pairs below 1.25× luminance as a diagnostic. The earlier audit counted 14 of 48 under its own fixture. Compare GPU time with the same internal and output sizes. Keep offscreen, synthetic and physical evidence separate.

Run the retained-feedback probe for all twelve worlds, four moods and nine energy stops. Check clean capture and matching stage output with identical performance inputs while varying only assistance.

## Local preview guide

Open `bloodrave/.blood/previews/expressive/` in the build workspace. The three files are silent 60 Hz scripted replays. The accompanying README gives the frame sequence in detail.

- **feedback.mp4** shows a short tap at 2.30 s and a successful charge at 5 s, an early release at 6.40 s and a forward hit at 8 s. Compare Overdrive without RT at 12 s and with RT at 14.25 s. In Guided, watch an early tap at 17.40 s, a late hold at 21.10 s and the original release target at 23 s. A tap pressed at 27 s releases late at 27.10 s. Conductor shows a missing RT at 32 s and a coordinated release at 37.50 s.

- **performance.mp4** places v2.2.0 on the left and the candidate on the right. Rows are Tunnel, Jelly and Laser. Watch the beat and halfway releases at 0.50 s and 1.75 s, rapid taps at 2.50 s, regular taps at 4.50 s, and a full charge from 7 to 9 s. Compare Reveal at 12.50 s, Overdrive at 16 s, Color Burst at 19.50 s and all three at 23 s.
- **practice.mp4** shows the local invitation, G at 2 s, Drop at 3 s, Timing at 7 s and Space at 9 s. Keyboard trigger demos start at 12.22 and 15.70 s. Change color during the hold from 19 to 21 s. A simulated controller connects at 22 s and accepts Guided at 22.50 s. Switch to Conductor at 26 s, hold A from 27.50 to 29.50 s, add RT at 29 s and rest. Off appears at 32.50 s and Pulse at 33 s.
