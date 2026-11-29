# Airway Practice

Airway Practice is an iPhone trainer for one part of video laryngoscopy: finding the view of the airway, losing it, and getting it back. It is for paramedics, residents and students who have a phone, and do not have a simulation lab on hand.

It was built for #BuildHybridAI on iOS. The coach tries Apple's on-device model first for a rep. With the learner's permission for that rep, a Firebase AI Logic hybrid session can fall back to Gemini if the iPhone model can't give an answer.

For the tested Release revision, the offline walkthrough and the signed-device test list, see the [judge setup and evidence](docs/judge/README.md).

## Why it exists

- Trainees need at least 50 intubations to reach 90% success within two attempts, and that figure comes mostly from elective cases ([Buis et al., 2016](https://pubmed.ncbi.nlm.nih.gov/26711127/)).
- A good view matters. In a national emergency airway registry study of trauma patients, first-pass success was 90% with video laryngoscopy and 79% with direct laryngoscopy ([PubMed 34417072](https://pubmed.ncbi.nlm.nih.gov/34417072/)).
- The usual way to rehearse is a manikin. Laerdal lists its adult Airway Management Trainer at $3,190 ([Laerdal](https://laerdal.com/us/item/25000033)).

A learner can lose the view many times on a phone before the first time it happens with a patient.

## What it does

- **A guided rep.** Find the epiglottis, lift to a useful view of the glottic opening and mark it, ease off until it is gone, then get it back and mark it again.
- **Answers before feedback.** On each marked view the learner tags the epiglottis and the opening and estimates how much of the opening was visible (POGO). Nothing is graded until both views are answered.
- **A review.** The reference outlines and ranges appear next to the learner's own.
- **An authored drill.** The review offers on-screen practice based on the recorded findings. A clean rep can offer an optional repeat.
- **A coach for the rep.** A model selects a finding. The app checks its support, supplies the figures and chooses the next drill.
- **A debrief for the session.** After two guided reps, review a verified finding and start the assigned drill. A model can select evidence across up to ten saved reps and rank the authored drills. The app supplies a built-in finding and drill when the selection is unsupported or unavailable.
- **Two examples.** From home, explore the scripted four-rep histories offline. Each has a prewritten explanation. Starting personal practice from either example uses your own baseline.

## How it uses Firebase AI Logic

Both coaching tasks run through `FirebaseAI.generativeModelSession` with a hybrid model, in [App/FirebaseCoach.swift](App/FirebaseCoach.swift). The two tasks use the two models in opposite orders.

```mermaid
flowchart LR
    R[One rep's results] --> A[Apple on-device model]
    A -- unavailable or request fails, with consent for this rep --> G[Gemini]
    S[Up to ten reps] --> G2[Gemini]
    G2 -- no connection, or the call fails --> A2[Apple on-device model]
```

| Task | First model | Fallback | Why |
|---|---|---|---|
| Note on one rep | Apple Foundation Models, on the iPhone | Gemini can answer if the iPhone model is unavailable or the request fails, after a yes for that rep. | The input is five sentences. On the phone it is private, free and works with no signal. |
| Debrief of a session | Gemini | Apple Foundation Models | With consent, Gemini reviews a sequence of saved reps and ranks the authored drills. A learner can also request an offline debrief. |

- **Structured output.** Both providers return an `@Generable` selection (`EvidenceNote`) containing a citation and ordered drill identifiers. The app checks these against the scored findings before displaying the result.
- **The route is shown.** Every answer is labelled "On-device coaching" or "Cloud coaching", from the model version in the response.
- **App Check** is enforced on the cloud call.
- **Remote Config** can change the Gemini model (`coach_cloud_model`) and provide additional coaching instructions (`coach_instructions`). App instructions always require the model to describe only the supplied training facts, omit clinical advice and technique instructions, and distinguish a shared POGO range from equal opening size. The app supplies the drills. Local-only coaching uses cached settings or built-in defaults without waiting for a fetch. The app attempts a refresh only on a route the learner has authorized to use the cloud. The coach log identifies the source of each setting.

Signed build 9 gave an on-device session debrief on a physical iPhone in Airplane Mode with Wi-Fi off. After Wi-Fi returned and the learner consented, Gemini reviewed the same two scripted reps. Both identified the high POGO estimate. The offline answer also made an unsupported claim about recovery. This run verified both routes. Comparative coaching accuracy is still open.

### What a model is sent

A rep summary contains the tag findings, the estimated and reference POGO ranges, and the seconds between the two marks. Session debriefs also receive match and mismatch totals across the selected reps. The model receives training results only. [Core/RepSummary.swift](Core/RepSummary.swift) builds the text and is covered by tests.

## Run it

| Requirement | Version |
|---|---|
| Xcode | 26 or later |
| iOS simulator or iPhone | iOS 26 or later |
| On-device coaching | An iPhone or Mac with Apple Intelligence |

**Without Firebase.** Open `TabletopTrainer.xcodeproj`, choose the **TabletopTrainer** scheme and run it in a simulator. Choose **Start a guided rep**. The rep, the review and the drill all work. Every build uses the same 13 rendered BodyParts3D stills for the default lesson. The landmark outlines and POGO ranges are authored references awaiting clinical review.

**With your own Firebase project.**

1. Create a Firebase project and register an iOS app with bundle ID `com.intublade.tabletoptrainer`.
2. Turn on AI Logic with the Gemini Developer API, and let it enforce App Check.
3. Put the project's `GoogleService-Info.plist` in this folder. It is ignored by git.
4. Under App Check, register a debug token and add it to that plist as the string `APP_CHECK_DEBUG_TOKEN`.
5. Run `TRAINER_FIREBASE=1 ruby generate.rb` (it needs the `xcodeproj` gem) and open `TabletopTrainerFirebase.xcodeproj`.

Finish a guided rep and use **Coach on this iPhone** or **Allow cloud fallback** on the review. After two reps, **Debrief guided reps** appears on the first screen.

## Tests

- `swift test` checks the bundled stills and references, the rep's rules, the summary a model is sent, what is kept of a model's reply, and the saved session.
- The judge acceptance tests run without inference. Legacy live hybrid checks require the separate test-runner opt-in `TRAINER_LIVE_COACHING=1`. The frozen comparison has its own two physical-iPhone phases. [Operator instructions](docs/coaching-review/evaluation/README.md).

## What is not done

- No learner has been tested with it.
- The rep is driven by on-screen Lift and Release buttons. Driving it from a real blade is research work, described in [docs/RESEARCH-BUILD.md](docs/RESEARCH-BUILD.md).
- The drills and reference ranges are authored for this exercise and need independent review.
- It does not replace a manikin. There is no tissue feel and no tube.
- Next steps are a physical practice mouth and a learner pilot.

[BUILD-LOG.md](BUILD-LOG.md) is the dated record of what was built, what failed and what was measured.

## License

The app code is Apache 2.0. See [LICENSE](LICENSE). The bundled BodyParts3D renders and their derived references carry separate attribution. [Airway anatomy and license](Core/Resources/GuidedAirway/ATTRIBUTION.md).
