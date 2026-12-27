// Party auras and Aegis of Dawn on the player themselves: what the buff column shows (Social_DrawBuffs, cl_social.qc).
// Numbers: sh_auras.qc. The server sends the list when it changes (CSQC_AURAS); seconds left, so the clocks needn't match.

float aura_until[AURAS + 1];
float aegis_until;

void() Auras_Read =
{
	float i, n, aura, left;

	for (i = 1; i <= AURAS; i++)
		aura_until[i] = 0;
	n = readbyte();
	for (i = 0; i < n; i++)
	{
		aura = readbyte();
		left = readfloat();
		if (aura >= 1 && aura <= AURAS)
			aura_until[aura] = time + left;
	}
	left = readfloat();
	aegis_until = left > 0 ? time + left : 0;
};

string(float secs) Auras_TimeText = // "5m", "42"
{
	if (secs > 60)
		return strcat(ftos(ceil(secs / 60)), "m");
	return ftos(ceil(secs));
};

string(float aura) Auras_Tip =
{
	string tip = strcat("^6", Aura_Name(aura));
	float e, amount;
	for (e = 1; e <= JEWEL_EFFECTS; e++)
	{
		amount = Aura_Effect(aura, e);
		if (amount > 0)
			tip = strcat(tip, sprintf("\n^7+%g%s", amount, Jewel_EffectName(e)));
	}
	return tip;
};
