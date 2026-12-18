/*reusable code to draw/edit/etc some generic text object*/
/*consult the brief blurb above each function to see what it does*/

/*this file deals with textfield_t pointers. allocate your textfield somewhere yourself (probably as a global, this is QC after all), before invoking this code with a pointer to it*/
#define TEXTFIELD_LINES 200i
typedef struct
{
	string lines[TEXTFIELD_LINES];
	int cursorline;
	int cursorcol;
	int linecount;
	int dirty;	//TRUE only after an actual text change (not fill/nav/click)
	int scrollline;	//first line drawn (set by draw, used by mouse click)
	int truncated;	//fill dropped lines past TEXTFIELD_LINES: caller must not splice-save
} textfield_t;

/*this is a text description thing*/
typedef struct
{
	string name;
	string desc;
} textfield_linedesc_t;

/*clamp cursor into the buffer; cursorline -1 = inactive (no lines, or Esc)*/
static void(textfield_t *fld) textfield_clampcursor =
{
	int len;
	if (fld->linecount <= 0)
	{
		fld->linecount = 0i;
		fld->cursorline = -1i;
		fld->cursorcol = 0i;
		return;
	}
	if (fld->linecount > TEXTFIELD_LINES)
		fld->linecount = TEXTFIELD_LINES;
	if (fld->cursorline >= fld->linecount)
		fld->cursorline = fld->linecount - 1i;
	if (fld->cursorline < 0)
	{
		fld->cursorcol = 0i;
		return;
	}
	len = strlen(fld->lines[fld->cursorline]);
	if (fld->cursorcol > len)
		fld->cursorcol = len;
	if (fld->cursorcol < 0)
		fld->cursorcol = 0i;
};

/*destroys the contents of a text field, releasing strings to the system (and clears ready for reuse)*/
void(textfield_t *fld) textfield_clean =
{
	while(fld->linecount > 0)
	{
		fld->linecount = fld->linecount - 1i;
		strunzone(fld->lines[fld->linecount]);
		fld->lines[fld->linecount] = (string)__NULL__;
	}
	fld->cursorline = -1i;
	fld->cursorcol = 0i;
	fld->dirty = FALSE;
	fld->truncated = FALSE;
};

/*fill a text field with data from a string. new lines are supported, but leading tabs will be stripped.
A final line without a trailing newline is kept. Lines past TEXTFIELD_LINES are dropped and
fld->truncated is set so the caller can refuse a splice-save that would lose them.*/
void(textfield_t *fld, string text) textfield_fill =
{
	string line;
	float start, end, term, tlen;

	while(fld->linecount > 0)
	{
		fld->linecount = fld->linecount - 1i;
		strunzone(fld->lines[fld->linecount]);
		fld->lines[fld->linecount] = (string)__NULL__;
	}
	fld->cursorline = -1i;
	fld->cursorcol = 0i;
	fld->dirty = FALSE;
	fld->truncated = FALSE;
	if (!text)
		return;
	tlen = strlen(text);
	start = 0;
	for(;;)
	{
		if (start > tlen)
			break;
		end = strstrofs(text, "\n", start);
		if (end < 0)
			end = tlen;
		term = end;
		if (term > start)
		{
			if (text[term-1] == '\r')
				term -= 1;
		}
		while(start < term)
		{
			if (text[start] != '\t')
				break;
			start += 1;
		}
		if (fld->linecount >= TEXTFIELD_LINES)
		{
			/*only truncated if there is real content left to drop*/
			if (term > start || end < tlen)
				fld->truncated = TRUE;
			break;
		}
		line = substring(text, start, term - start);
		fld->lines[fld->linecount] = strzone(line);
		fld->linecount = fld->linecount + 1i;
		if (end >= tlen)
			break;
		start = end + 1;
		if (start > tlen)
			break;
		/*trailing newline: no extra empty line (matches splice body format)*/
		if (start == tlen)
			break;
	}
	textfield_clampcursor(fld);
};


/*draws the text field on the screen at a given position.
Draw is capped to the screen bottom (above the shell bottom bar) and the
completion box is capped, so a 200-line body cannot paint over the HUD.*/
void(vector pos, textfield_t *fld, textfield_linedesc_t *fields) textfield_draw =
{
	string t;
	string cmd;
	int l;
	int nummatches;
	int lastmatch;
	float llen;
	float maxy;
	int shown;
	int first;
	int maxrows;
	textfield_clampcursor(fld);
	maxy = vidsize_y - ca_bottom_h() - 8;
	/*scroll window follows the cursor so long bodies stay editable*/
	maxrows = floor((maxy - pos_y) / 8) + 1;
	if (maxrows < 1)
		maxrows = 1;
	first = 0;
	if (fld->cursorline >= maxrows)
		first = fld->cursorline - maxrows + 1;
	if (first > 0)
	{
		if (first + maxrows > fld->linecount)
			first = fld->linecount - maxrows;
		if (first < 0)
			first = 0;
	}
	fld->scrollline = first;
	for (l = first; l < fld->linecount; l+=1i, pos_y += 8)
	{
		if (pos_y > maxy)
			break;
		if (l == fld->cursorline)
		{
			if ((cltime * 4) & 1)
			{
				t = substring(fld->lines[l], 0, fld->cursorcol);
				drawrawstring(pos, t, '8 8 0', '1 1 1', 1, 0);
				drawrawstring(pos + (0+fld->cursorcol) * '8 0 0', "\x0b", '8 8 0', '1 0 0', 1, 0);
				t = substring(fld->lines[l], fld->cursorcol+1, -1);
				drawrawstring(pos + (1+fld->cursorcol) * '8 0 0', t, '8 8 0', '1 1 1', 1, 0);
				continue;
			}
		}
		drawrawstring(pos, fld->lines[l], '8 8 0', '1 1 1', 1, 0);
	}
	if (fld->linecount > l)
		drawrawstring(pos, sprintf("... %i more lines (scroll by clicking / arrows)", fld->linecount - l), '8 8 0', CA_WARN, 1, 0);

	if (fld->cursorline < 0)
		return;
	if (!fields)
		return;
	pos_y += 8;
	pos_x += 64;
	if (pos_y > maxy)
		return;
	cmd = fld->lines[fld->cursorline];
	llen = strstrofs(cmd, " ");
	if (llen < 0f)
		llen = strlen(cmd);
	cmd = substring(cmd, 0, llen);
	if (llen == 0)
		return;

	/*show command completion box*/
	nummatches = 0;
	lastmatch = -1;
	for (l = 0; fields[l].name; l+=1)
	{
		if (!strncmp(fields[l].name, cmd, llen))
		{
			nummatches += 1;
			lastmatch = l;
			/*if its an exact match, then stop here*/
			if (cmd == fields[l].name)
			{
				nummatches = 1;
				break;
			}
		}
	}

	if (nummatches == 1)
	{
		if (lastmatch >= 0)
		{
			if (strlen(fields[lastmatch].name) == llen)
			{
				drawrawstring(pos, fields[lastmatch].desc, '8 8 0', '0 1 1', 1, 0);
				return;
			}
		}
	}
	shown = 0;
	for (l = 0; fields[l].name; l+=1)
	{
		if (shown >= 12)
			break;
		if (pos_y > maxy)
			break;
		if (!strncmp(fields[l].name, cmd, llen))
		{
			drawrawstring(pos, fields[l].name, '8 8 0', '0 1 1', 1, 0);
			pos_y += 8;
			shown += 1;
		}
	}
};

/*send the entire text field into the localcmd builtin, newlines and all*/
void(textfield_t *fld) textfield_localcmd =
{
	int l;
	for (l = 0i; l < fld->linecount; l+=1i)
	{
		localcmd(fld->lines[l]);
		localcmd("\n");
	}
};

/*returns the current contents of the text field as a single tempstring (strcat, woo)*/
string(textfield_t *fld) textfield_strcat =
{
	int l;
	string res;
	for (l = 0i; l < fld->linecount; l+=1i)
	{
		res = strcat(res, fld->lines[l], "\n");
	}
	return res;
};

/*if the user clicks+presses+etc upon the text field, do the magic here
the caller will need to track selected wigit themselves.
Key codes are the engine K_* constants (cl_defs.qc): K_BACKSPACE=127,
K_DEL=148 (not 8), K_ENTER=13, K_ESCAPE=27, arrows 128-131, Home/End 151/152.
Navigation and clicks never set dirty; only real text changes do.*/
float(textfield_t *fld, float keyc, float unic, vector m) textfield_key
{
	int i;
	string l, r;
	/*mouse: place cursor, clamped into the buffer*/
	if (keyc == K_MOUSE1)
	{
		if (fld->linecount <= 0)
		{
			fld->cursorline = -1i;
			fld->cursorcol = 0i;
			return TRUE;
		}
		fld->cursorline = fld->scrollline + floor(m_y / 8);
		fld->cursorcol = floor(m_x / 8);
		if (fld->cursorline < 0)
			fld->cursorline = 0i;
		if (fld->cursorcol < 0)
			fld->cursorcol = 0i;
		textfield_clampcursor(fld);
		return TRUE;
	}
	if (fld->cursorline < 0)
	{
		/*inactive: a printable char starts line 0 of an empty field*/
		if (fld->linecount == 0)
		{
			if (unic >= 32)
			{
				if (unic < 127)
				{
					fld->lines[0] = strzone(chr2str(unic));
					fld->linecount = 1i;
					fld->cursorline = 0i;
					fld->cursorcol = 1i;
					fld->dirty = TRUE;
					return TRUE;
				}
			}
		}
		return FALSE;
	}
	textfield_clampcursor(fld);
	if (fld->cursorline < 0)
		return FALSE;
	/*escape: deactivate, no text change*/
	if (keyc == K_ESCAPE)
	{
		fld->cursorline = -1i;
		fld->cursorcol = 0i;
		return TRUE;
	}
	/*backspace (127)*/
	if (keyc == K_BACKSPACE)
	{
		if (fld->cursorcol > 0)
		{
			l = substring(fld->lines[fld->cursorline], 0, fld->cursorcol-1);
			r = substring(fld->lines[fld->cursorline], fld->cursorcol, -1);
			strunzone(fld->lines[fld->cursorline]);
			fld->lines[fld->cursorline] = strzone(strcat(l, r));
			fld->cursorcol = fld->cursorcol - 1i;
			fld->dirty = TRUE;
		}
		else if (fld->cursorline > 0)
		{
			/*at the start of the line, merge the line with the previous*/
			l = fld->lines[fld->cursorline - 1i];
			r = fld->lines[fld->cursorline];
			fld->cursorcol = strlen(l);
			l = strzone(strcat(l, r));
			strunzone(fld->lines[fld->cursorline - 1i]);
			strunzone(fld->lines[fld->cursorline]);
			fld->lines[fld->cursorline - 1i] = l;
			for (i = fld->cursorline; i < fld->linecount - 1i; i+=1)
				fld->lines[i] = fld->lines[i + 1i];
			fld->linecount = fld->linecount - 1i;
			fld->lines[fld->linecount] = (string)__NULL__;
			fld->cursorline = fld->cursorline - 1i;
			fld->dirty = TRUE;
		}
		return TRUE;
	}
	/*delete (148): char at cursor, cursor stays put; at EOL merge next line*/
	if (keyc == K_DEL)
	{
		if (fld->cursorcol < strlen(fld->lines[fld->cursorline]))
		{
			l = substring(fld->lines[fld->cursorline], 0, fld->cursorcol);
			r = substring(fld->lines[fld->cursorline], fld->cursorcol + 1, -1);
			strunzone(fld->lines[fld->cursorline]);
			fld->lines[fld->cursorline] = strzone(strcat(l, r));
			fld->dirty = TRUE;
		}
		else if (fld->cursorline + 1i < fld->linecount)
		{
			l = fld->lines[fld->cursorline];
			r = fld->lines[fld->cursorline + 1i];
			l = strzone(strcat(l, r));
			strunzone(fld->lines[fld->cursorline]);
			strunzone(fld->lines[fld->cursorline + 1i]);
			fld->lines[fld->cursorline] = l;
			for (i = fld->cursorline + 1i; i < fld->linecount - 1i; i+=1)
				fld->lines[i] = fld->lines[i + 1i];
			fld->linecount = fld->linecount - 1i;
			fld->lines[fld->linecount] = (string)__NULL__;
			fld->dirty = TRUE;
		}
		/*at end of last line: nothing to delete, not dirty*/
		return TRUE;
	}
	/*home / end / arrows: navigation only, never dirty, never junk chars*/
	if (keyc == K_HOME)
	{
		fld->cursorcol = 0i;
		return TRUE;
	}
	if (keyc == K_END)
	{
		fld->cursorcol = strlen(fld->lines[fld->cursorline]);
		return TRUE;
	}
	if (keyc == K_LEFTARROW)
	{
		if (fld->cursorcol > 0)
			fld->cursorcol = fld->cursorcol - 1i;
		return TRUE;
	}
	if (keyc == K_RIGHTARROW)
	{
		if (fld->cursorcol < strlen(fld->lines[fld->cursorline]))
			fld->cursorcol = fld->cursorcol + 1i;
		return TRUE;
	}
	if (keyc == K_UPARROW)
	{
		if (fld->cursorline > 0)
			fld->cursorline = fld->cursorline - 1i;
		textfield_clampcursor(fld);
		return TRUE;
	}
	if (keyc == K_DOWNARROW)
	{
		if (fld->cursorline + 1i < fld->linecount)
			fld->cursorline = fld->cursorline + 1i;
		textfield_clampcursor(fld);
		return TRUE;
	}
	/*return: split line; refused (not dirty) at the 200-line cap*/
	if (keyc == K_ENTER || keyc == K_KP_ENTER)
	{
		if (fld->linecount >= TEXTFIELD_LINES)
		{
			print("Textfield: 200-line cap reached, Enter ignored.\n");
			return TRUE;
		}
		/*shift trailing lines down (indices cursorline+2 .. linecount)*/
		for (i = fld->linecount; i > fld->cursorline + 1i; i-=1)
			fld->lines[i] = fld->lines[i - 1i];
		fld->lines[fld->cursorline + 1i] = strzone(substring(fld->lines[fld->cursorline], fld->cursorcol, -1));
		r = strzone(substring(fld->lines[fld->cursorline], 0, fld->cursorcol));
		strunzone(fld->lines[fld->cursorline]);
		fld->lines[fld->cursorline] = r;
		fld->linecount = fld->linecount + 1i;
		fld->cursorline = fld->cursorline + 1i;
		fld->cursorcol = 0i;
		fld->dirty = TRUE;
		return TRUE;
	}
	/*printable char only: control/arrow/escape codes never append*/
	if (unic >= 32)
	{
		if (unic < 127)
		{
			l = substring(fld->lines[fld->cursorline], 0, fld->cursorcol);
			r = substring(fld->lines[fld->cursorline], fld->cursorcol, -1);
			strunzone(fld->lines[fld->cursorline]);
			fld->lines[fld->cursorline] = strzone(strcat(l, chr2str(unic), r));
			fld->cursorcol = fld->cursorcol + 1i;
			fld->dirty = TRUE;
			return TRUE;
		}
	}
	return FALSE;
}
