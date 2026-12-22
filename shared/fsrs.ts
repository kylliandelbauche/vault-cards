import { calculateLearningSteps, fsrs, Rating, StrategyMode } from 'ts-fsrs'

export const fsrsSettings = { request_retention: 0.9, enable_fuzz: false }

// L’API fsrs() de ts-fsrs 6 conserve le modèle FSRS-6 du port Swift.
// Les pas « Moyen » étaient arrondis à la minute en 5.4.2 (5 min 30 → 6 min).
// Arrondir le délai avant le calcul commun à l’aperçu et à la note conserve les dates historiques.
export const scheduler = fsrs({
  ...fsrsSettings,
  learning_steps: ['1m', '10m'],
  relearning_steps: ['10m'],
}).useStrategy(StrategyMode.LEARNING_STEPS, (config, state, step) => {
  const steps = calculateLearningSteps(config, state, step)
  const hard = steps[Rating.Hard]
  if (!hard) return steps
  return { ...steps, [Rating.Hard]: { ...hard, scheduledMinutes: Math.round(hard.scheduledMinutes) } }
})
