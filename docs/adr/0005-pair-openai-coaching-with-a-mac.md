# Pair OpenAI coaching with a Mac

The trainer uses an authenticated, loopback-only Mac relay backed by the operator’s existing ChatGPT sign-in in Codex CLI. The iPhone can connect through a trusted private HTTPS proxy. The app carries no provider credential and does not create a learner account. Each request contains only structured simulated scores, after the learner confirms that request.

A rep uses Apple Foundation Models first. A consented session debrief uses OpenAI first. Both keep the authored drill available if neither model returns usable output. The relay accepts one request at a time and validates the allowed input and output fields.
