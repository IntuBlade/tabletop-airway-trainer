# Airway Practice

Airway Practice is an iPhone trainer for one part of video laryngoscopy: finding the view of the airway, losing it, and getting it back. It is for paramedics, residents and students who have a phone, and do not have a simulation lab on hand.

Airway Practice started as a #BuildHybridAI prototype. The current trainer uses Apple's on-device model and can pair with a private Mac relay running OpenAI Codex through an existing ChatGPT sign-in.

## Why it exists

- Trainees need at least 50 intubations to reach 90% success within two attempts, and that figure comes mostly from elective cases ([Buis et al., 2016](https://pubmed.ncbi.nlm.nih.gov/26711127/)).
- A good view matters. In a national emergency airway registry study of trauma patients, first-pass success was 90% with video laryngoscopy and 79% with direct laryngoscopy ([PubMed 34417072](https://pubmed.ncbi.nlm.nih.gov/34417072/)).
- The usual way to rehearse is a manikin. Laerdal lists its adult Airway Management Trainer at $3,190 ([Laerdal](https://laerdal.com/us/item/25000033)).

A learner can lose the view many times on a phone before the first time it happens with a patient.

## What it does

- **A guided rep.** Find the epiglottis, lift to a useful view of the glottic opening and mark it, ease off until it is gone, then get it back and mark it again.
- **Answers before feedback.** On each marked view the learner tags the epiglottis and the opening and estimates how much of the opening was visible (POGO). Nothing is graded until both views are answered.
- **A review.** The reference outlines and ranges appear next to the learner's own.
- **A drill we wrote.** The review always shows one of four reviewed drills, chosen from the rep's results by plain code.
- **A coach for the rep.** A model reads the rep and writes one observation and one question to carry into the next rep.
- **A debrief for the session.** A model reads up to ten saved reps, writes the pattern across them, and puts our drills in order.

## Coaching

| Task | First route | Fallback |
|---|---|---|
| Note on one rep | Apple Foundation Models on the device | OpenAI after the learner allows it for that rep |
| Session debrief | OpenAI after the learner selects which session to send | Apple Foundation Models when available |

The trainer always shows a built-in drill. The coach reads only simulated tag results, POGO bands and elapsed time. It receives no images, names or patient data. The review shows which route produced an answer.

## Run it

Open `TabletopTrainer.xcodeproj` in Xcode 26 or later and run the **TabletopTrainer** scheme on iOS 26 or later. **Start a guided rep** works with no connection. On-device model coaching also requires Apple Intelligence.

### Pair OpenAI

1. On a Mac with Codex CLI installed, use its existing ChatGPT sign-in. `codex login status` should report that you are logged in using ChatGPT.
2. Run `python3 Tools/openai_coach.py`. The relay listens only on the Mac’s loopback interface and creates a private pairing file at `~/.config/intublade-trainer/pairing-code`.
3. In the trainer, open **OpenAI coach settings** and enter the pairing code. Use a trusted private HTTPS proxy that forwards to the Mac’s relay and preserves the Authorization header. An existing Tailscale Serve connection can provide this for both the simulator and iPhone. Enter that private HTTPS URL ending in `/coach`. Keep the relay off the public internet.
4. Finish a guided rep and choose **Allow cloud fallback**. After two reps, you can also open the session debrief and choose **Debrief with OpenAI**.

The phone stores its pairing code in Keychain. The relay uses the ChatGPT subscription route exclusively and takes no OpenAI API key. Keep the Mac and relay running while using OpenAI coaching.

## Tests

Run `swift test` for core rules. The simulator UI suite covers normal practice and consent. For the live subscription tests, pass `TEST_RUNNER_TRAINER_COACH_URL` and `TEST_RUNNER_TRAINER_COACH_CODE_FILE` to `xcodebuild` and select `testConsentedRepUsesLiveOpenAI` and `testConsentedSessionUsesLiveOpenAI`.

## What is not done

- No learner has been tested with it.
- The rep is driven by on-screen Lift and Release buttons. Driving it from a real blade is research work, described in [docs/RESEARCH-BUILD.md](docs/RESEARCH-BUILD.md).
- The drills and reference ranges are authored for this exercise and need independent review.
- It does not replace a manikin. There is no tissue feel and no tube.

[BUILD-LOG.md](BUILD-LOG.md) is the dated record of what was built, what failed and what was measured.

## License

Apache 2.0. See [LICENSE](LICENSE).
