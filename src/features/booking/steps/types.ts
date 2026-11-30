import type { Draft } from '../validation';

// What every step receives from the stepper.
export type StepProps = {
  draft: Draft;
  patch: (p: Partial<Draft>) => void;
  today: string; // today's date in the business time zone
  minor: boolean;
};
