# Recent Music summary on Mac

## Job

After the person unlocks Pastport history, let them explicitly ask MusicKit for recent Apple Music items and see when returned items were last played, grouped by day.

## Behavior

- Nothing is read until the person selects **Check the last 7 days**.
- Pastport asks for MusicKit authorization when needed, then requests recent `Song` items.
- Swift groups only returned `lastPlayedDate` values from at most 100 recent items into seven daily counts. The UI does not show song or artist names.
- This is a count of returned items with recent timestamps. It is not minutes listened, a complete play count, or proof that a whole song was heard.
- MusicKit may contact Apple Music. No Safari history is included in the request or joined with the result.
- Results stay in memory and are cleared when Pastport locks. No background tracking or playback controls are added.

## Later boundary

EchoHunt playback remains in EchoHunt. A future duration feature would need an explicit, user-started session record from the player that owns playback; Pastport must not infer focus or sleep effects from nearby browser or health data.
