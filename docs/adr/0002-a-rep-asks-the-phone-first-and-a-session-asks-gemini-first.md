# A rep asks the phone first, and a session asks Gemini first

Originally, both coaching tasks used one hybrid session with the on-device model and Gemini, in opposite orders. A rep summary is five sentences, so the on-device model reads it first: that is private, free and works with no signal, and Gemini is used only after the learner allows it for that rep. A session debrief reads up to ten reps, and on that the on-device model ranked a skill the learner had never missed while Gemini ranked the right one, so Gemini is asked first and the on-device model answers when the cloud call fails.

The provider choice was superseded by [the OpenAI relay decision](0005-pair-openai-coaching-with-a-mac.md). The consent requirement and the order of the local and remote routes carry forward.
