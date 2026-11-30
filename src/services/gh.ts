import { Auth } from "@timmo001/effect-gh";
import { layer } from "@timmo001/effect-gh/cli";
import { Effect, Layer } from "effect";
import { RuntimeConfig } from "../config";

const ghOptions = Effect.gen(function* () {
  const config = yield* RuntimeConfig;

  return {
    timeout: config.timeoutMs,
    env: { GIT_TERMINAL_PROMPT: "0" },
  };
});

/** The gh CLI, for what only it can do, such as opening the browser. */
export const ghLayer = Layer.unwrap(Effect.map(ghOptions, layer));

/** GitHub's API with the token of the account gh is signed in to. */
export const githubLayer = Layer.unwrap(
  Effect.map(ghOptions, (options) =>
    Auth.layerFromGhCli({ timeout: options.timeout }, options),
  ),
);
