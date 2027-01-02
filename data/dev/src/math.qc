float(float deg) deg2rad =
{
    return deg * 3.14159265 / 180;
};

vector(vector a, vector b) cross =
{
    return [ a[1]*b[2] - a[2]*b[1],
             a[2]*b[0] - a[0]*b[2],
             a[0]*b[1] - a[1]*b[0] ];
};

float(float min, float max) random_range =
{
    return min + (random() * (max - min));
};

// Diminishing returns on skill damage bonus (2026-12-09): +0.1/pt to 200,
// +0.075/pt from 200-400, +0.04/pt beyond 400 (late slopes raised 2027-01-01:
// L90+ trash took ~19s to kill while 6 hits killed the player, and Renown's
// extra skill was worth almost nothing past 200). Spreading points across
// skills still beats dumping everything into one (fixes Renown mono-dumping).
// At skill 200 the bonus is 20, at 400 it is 35, at 600 it is 43.
float(float skill) Skill_DamageBonus =
{
	if (skill <= 200)
		return skill * 0.1;
	if (skill <= 400)
		return 20 + (skill - 200) * 0.075;
	return 35 + (skill - 400) * 0.04;
};

/*
 * misc_math.qc
 *
 * Author: Joshua Skelton joshua.skelton@gmail.com
 *
 * A collection of helpful math functions.
 */

// Forward declarations
float(float value, float minValue, float maxValue) clamp;
float(float a, float b) mod;
float(float x) sign;
float(float value, float minValue, float maxValue) wrap;

/*
 * clamp
 *
 * Limits the given value to the given range.
 *
 * value: A number
 *
 * minValue: The minimum value of the range
 *
 * maxValue: The maximum value of the range
 *
 * Returns: A number within the given range.
 */
 
float(float value, float minValue, float maxValue) clamp =
{
    if (value < minValue) {
        return minValue;
    }
    else if (value > maxValue) {
        return maxValue;
    }

    return value;
};
 
/*
 * sign
 *
 * Returns an indication of the sign of the given number.
 *
 * x: A number
 *
 * Returns: -1 if x < 0, 0 if x == 0, 1 if x > 0.
 */
float(float x) sign =
{
    if (x > 0)
		return 1;
    else if (x < 0)
        return -1;

    return 0;
};

/*
 * wrap
 *
 * Limits the given value to the given range and will wrap the value to the
 * the other end of the range if exceeded.
 *
 * value: A number
 *
 * minValue: The minimum value of the range
 *
 * maxValue: The maximum value of the range
 *
 * Returns: A number within the given range.
 */
float(float value, float minValue, float maxValue) wrap =
{
	float range = maxValue - minValue;
    return mod(value - minValue, range + 1) + minValue;
};