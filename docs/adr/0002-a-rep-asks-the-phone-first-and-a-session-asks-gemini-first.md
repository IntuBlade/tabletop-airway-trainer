# A rep asks the phone first, and a session asks Gemini first

The hybrid options use the on-device model and Gemini in opposite orders. A rep goes to the iPhone model first. When the learner allows cloud coaching for that rep, Gemini can receive its summary if the iPhone model is unavailable or the request fails. A session debrief reads up to ten reps. In testing, Gemini ranked the observed skill gap more accurately, so it goes first on the cloud route and the phone can answer if the cloud call fails.

Local-only coaching uses cached Remote Config values or built-in defaults without waiting for a fetch. The app attempts a refresh only after the learner authorizes a cloud route.
