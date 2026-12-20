#pragma once

// Pure, immutable snapshot of StellCore's DeltaT configuration.
// Built on the main thread and consumed by astronomy workers without touching StelCore.

struct AstroDeltaTSnapshot
{
	bool isCustom = false;
	double (*func)(double) = nullptr;
	double customCoeff[3] = {0.0, 0.0, 0.0};
	double customYear = 2000.0;
	double customNDot = 0.0;
	double deltaTnDot = 0.0;
	bool dontUseMoon = false;
	bool de430Active = false;
	bool de431Active = false;
	bool de440Active = false;
	bool de441Active = false;

	double compute(double jd) const;
};
