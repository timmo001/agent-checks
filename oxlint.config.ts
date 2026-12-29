import recommendedEffect from "@timmo001/oxlint-rules/configs/recommended-effect";

export default {
  extends: [recommendedEffect],
  ignorePatterns: [".agents/skills/**", "dist/**", "docs/**"],
  options: {
    typeAware: true,
    typeCheck: true,
    maxWarnings: 0,
  },
};
