#!/usr/bin/env python3
# apply.py <engine dir> : the event fast lane. Every anchor must be found exactly once.
import sys,os
R=sys.argv[1]
def ed(f,*prs):
    p=os.path.join(R,f); s=open(p,'rb').read(); crlf=b'\r\n' in s
    s=s.replace(b'\r\n',b'\n').decode('latin-1')
    for a,b in prs:
        assert s.count(a)==1,(f,s.count(a),a[:70]); s=s.replace(a,b)
    s=s.encode('latin-1'); s=s.replace(b'\n',b'\r\n') if crlf else s
    open(p,'wb').write(s)
ed('common/protocol.h',
("#define PEXT2_SERVERADVERTISE","#define PEXT2_FASTEVENTS			0x40000000	//Tremor: csqc events may be numbered and repeated in the unreliable part of packets, see clcfte_fastevents.\n#define PEXT2_SERVERADVERTISE"),
("PEXT2_VRINPUTS|PEXT2_LERPTIME) //warn","PEXT2_VRINPUTS|PEXT2_LERPTIME|PEXT2_FASTEVENTS) //warn"),
("#define PEXT2_DEPRECATEDORNEW		(","#define PEXT2_DEPRECATEDORNEW		(PEXT2_FASTEVENTS|"),
("#define svcfte_spawnstaticsound2	94	//*sigh*\n","#define svcfte_spawnstaticsound2	94	//*sigh*\n#define svcfte_fasteventack			100	// [short] newest csqc event the server has run. Tremor, part of PEXT2_FASTEVENTS.\n"),
("#define clcfte_stringcmd_seat	86\n","""#define clcfte_stringcmd_seat	86
#define clcfte_fastevents		100	//Tremor, part of PEXT2_FASTEVENTS. [byte] count [short] number of the first { [byte] size [...] the same data as follows a clcfte_qcrequest }[count]

#define FASTEVENTS_MAX			8	//most events that may be waiting (and so in one packet)
#define FASTEVENTS_BYTES		200	//most data those may hold. anything past either limit goes through the reliable channel.
"""))
ed('common/net.h',("	int in_fragment_start;\n} netchan_t;","""	int in_fragment_start;

	//PEXT2_FASTEVENTS. lives here so that both ends always forget their numbers together, in Netchan_Setup.
	struct
	{
		//receiver (server)
		unsigned short	lastrun;	//newest event that was run. older or equal numbers are repeats.
		qboolean		needack;	//the peer wants to know about lastrun.

		//sender (client)
		unsigned short	lastsent;	//newest number that was handed out.
		unsigned int	count;		//number of events waiting for their ack: lastsent-count+1 to lastsent
		unsigned int	size;		//bytes of data in use
		unsigned int	repeats;	//packets that carried the current set
		double			resendtime;
		unsigned short	len[8];		//FASTEVENTS_MAX
		qbyte			data[200];	//FASTEVENTS_BYTES
	} events;
} netchan_t;"""))
ed('common/net_chan.c',
('cvar_t	pext_predinfo = CVARD(','cvar_t	pext_fastevents = CVARD("pext_fastevents", "1", "Repeats csqc events (attacks, spells) in later packets until the server confirms them, instead of waiting a round trip after packet loss. Needs support from both ends, takes effect on the next connection.");\ncvar_t	pext_predinfo = CVARD('),
("		mask |= PEXT2_STUNAWARE;\n","		mask |= PEXT2_STUNAWARE;\n\n		if (pext_fastevents.ival)\n			mask |= PEXT2_FASTEVENTS;	//masked out again for nq, below.\n"),
('	Cvar_Register (&pext_predinfo, "Protocol Extensions");\n','	Cvar_Register (&pext_predinfo, "Protocol Extensions");\n	Cvar_Register (&pext_fastevents, "Protocol Extensions");\n'))
ed('client/client.h',("void CL_SendCmd (double frametime, qboolean mainloop);\n","void CL_SendCmd (double frametime, qboolean mainloop);\nvoid CL_FastEvents_Queue (int start);\nvoid CL_FastEvents_Ack (unsigned short num);\nvoid CL_FastEvents_Flush (void);\n"))
ed('client/pr_csqc.c',
("	const char *argtypes = PR_GetStringOfs(prinst, OFS_PARM1);\n\n	if (!cls.state)\n		return;\n\n	MSG_WriteByte(&cls.netchan.message, clcfte_qcrequest);\n","	const char *argtypes = PR_GetStringOfs(prinst, OFS_PARM1);\n	int start;\n\n	if (!cls.state)\n		return;\n\n	start = cls.netchan.message.cursize;\n	MSG_WriteByte(&cls.netchan.message, clcfte_qcrequest);\n"),
("	MSG_WriteByte(&cls.netchan.message, 0);\n	MSG_WriteString(&cls.netchan.message, eventname);\n","	MSG_WriteByte(&cls.netchan.message, 0);\n	MSG_WriteString(&cls.netchan.message, eventname);\n\n	CL_FastEvents_Queue(start);\n"))
ed('client/cl_input.c',
("void CL_SendCmd (double frametime, qboolean mainloop)\n{",'''/*
PEXT2_FASTEVENTS (Tremor)

The reliable channel has one message in flight. When that is lost it is only sent again after a full round trip, and
every later event waits behind it. So small events (attacks, spells) are numbered, kept here, and repeated in the
unreliable part of our packets until the server says it has run them. It runs each number once.

The order is that of the reliable channel: an event only comes here while nothing reliable is waiting, and when something
reliable does come along the events move into the reliable channel, ahead of it. Repeats of those are ignored by number.
*/
static size_t CL_FastEvents_Write (qbyte *out)
{	//out must have room for FASTEVENTS_BYTES+4+FASTEVENTS_MAX
	netchan_t *chan = &cls.netchan;
	unsigned short first = chan->events.lastsent - chan->events.count + 1;
	qbyte *o = out, *in = chan->events.data;
	unsigned int i, l;

	*o++ = clcfte_fastevents;
	*o++ = chan->events.count;
	*o++ = first & 0xff;
	*o++ = first >> 8;
	for (i = 0; i < chan->events.count; i++)
	{
		l = chan->events.len[i];
		*o++ = l;	//FASTEVENTS_BYTES fits
		memcpy(o, in, l);
		o += l;
		in += l;
	}
	return o-out;
}
static void CL_FastEvents_Clear (void)
{
	cls.netchan.events.count = 0;
	cls.netchan.events.size = 0;
	cls.netchan.events.repeats = 0;
}
//moves waiting events to the front of the unsent reliable message. they were always there before anything that is in it.
void CL_FastEvents_Flush (void)
{
	qbyte tmp[FASTEVENTS_BYTES+4+FASTEVENTS_MAX];
	sizebuf_t *msg = &cls.netchan.message;
	size_t l;

	if (!cls.netchan.events.count)
		return;
	l = CL_FastEvents_Write(tmp);
	CL_FastEvents_Clear();
	if (msg->overflowed)
		return;	//the connection is already lost.
	if (msg->cursize + l > msg->maxsize)
	{	//the reliable channel would have overflowed here too.
		msg->overflowed = true;
		return;
	}
	memmove(msg->data+l, msg->data, msg->cursize);
	memcpy(msg->data, tmp, l);
	msg->cursize += l;
}
//an event was just written to the reliable message, at start. take it back out if it can go the fast way.
void CL_FastEvents_Queue (int start)
{
	netchan_t *chan = &cls.netchan;
	int l = chan->message.cursize - (start+1);	//without the clcfte_qcrequest

	if (!(cls.fteprotocolextensions2 & PEXT2_FASTEVENTS))
		return;

	if (!chan->message.overflowed && !start && !chan->reliable_length && l > 0 &&
		cls.protocol == CP_QUAKEWORLD && cls.state == ca_active && cls.demoplayback == DPB_NONE && !NET_AddrIsReliable(&chan->remote_address) &&
		chan->events.count < FASTEVENTS_MAX && chan->events.size + l <= FASTEVENTS_BYTES)
	{
		memcpy(chan->events.data+chan->events.size, chan->message.data+1, l);
		chan->events.len[chan->events.count++] = l;
		chan->events.size += l;
		chan->events.lastsent++;
		chan->events.repeats = 0;	//send it with the very next packet
		chan->message.cursize = 0;
	}
	else
		CL_FastEvents_Flush();	//keep the order
}
void CL_FastEvents_Ack (unsigned short num)
{
	netchan_t *chan = &cls.netchan;
	unsigned int keep = (unsigned short)(chan->events.lastsent - num), i, drop, bytes;

	if (keep >= chan->events.count)
		return;	//nothing new (or nonsense)
	drop = chan->events.count - keep;
	for (i = 0, bytes = 0; i < drop; i++)
		bytes += chan->events.len[i];
	chan->events.count = keep;
	chan->events.size -= bytes;
	memmove(chan->events.len, chan->events.len+drop, keep*sizeof(chan->events.len[0]));
	memmove(chan->events.data, chan->events.data+bytes, chan->events.size);
}
//returns true if the packet carries events (and so should not be skipped).
static qboolean CL_FastEvents_Send (sizebuf_t *buf)
{
	qbyte tmp[FASTEVENTS_BYTES+4+FASTEVENTS_MAX];
	size_t l;

	if (!cls.netchan.events.count)
		return false;
	if (cls.netchan.message.cursize || !(cls.fteprotocolextensions2 & PEXT2_FASTEVENTS))
	{	//something reliable is about to go out, and is read first. don't let it overtake.
		CL_FastEvents_Flush();
		return false;
	}
	//two packets in a row, and then a few times per round trip. not in every packet, to keep it small.
	if (cls.netchan.events.repeats >= 2 && realtime < cls.netchan.events.resendtime && realtime > cls.netchan.events.resendtime-1)
		return false;
	l = CL_FastEvents_Write(tmp);
	if (buf->cursize + l > buf->maxsize/2)
		return false;
	SZ_Write(buf, tmp, l);
	cls.netchan.events.repeats++;
	cls.netchan.events.resendtime = realtime + 0.05;
	return true;
}

void CL_SendCmd (double frametime, qboolean mainloop)
{'''),
("	qboolean	dontdrop=false;\n	float usetime;","	qboolean	dontdrop=false;\n	qboolean	hasevents=false;\n	float usetime;"),
("			Z_Free(clientcmdlist);\n			clientcmdlist = next;\n		}\n	}\n\n	// if we're not doing clc_moves","			Z_Free(clientcmdlist);\n			clientcmdlist = next;\n		}\n\n		hasevents = CL_FastEvents_Send(&buf);\n	}\n\n	// if we're not doing clc_moves"),
("		if (pps_balance > 0 || dropcount >= 2 || dontdrop)","		if (pps_balance > 0 || dropcount >= 2 || dontdrop || hasevents)"))
ed('client/cl_main.c',("		case CP_QUAKEWORLD:\n			final[0] = clc_stringcmd;\n","		case CP_QUAKEWORLD:\n			CL_FastEvents_Flush();	//the last reliable goes out with these\n			final[0] = clc_stringcmd;\n"))
p=os.path.join(R,'client/cl_parse.c'); s=open(p,'rb').read(); a=b"\t\tcase svcfte_setanglebase:"; nl=b'\r\n' if b'\r\n' in s else b'\n'
assert s.count(a)==2 and s.index(b'void CLQW_ParseServerMessage')<s.index(a)<s.index(b'void CLNQ_ParseServerMessage')<s.rindex(a)
s=s.replace(a,b"\t\tcase svcfte_fasteventack:"+nl+b"\t\t\tCL_FastEvents_Ack(MSG_ReadShort());"+nl+b"\t\t\tbreak;"+nl+a,1); open(p,'wb').write(s)
ed('server/sv_user.c',
("static double SVFTE_ExecuteClientMove(",'''//PEXT2_FASTEVENTS (Tremor): csqc events that the client repeats until we confirm them. runs each number once, in order.
static void SV_ReadFastEvents(client_t *cl)
{
	unsigned int count = MSG_ReadByte();
	unsigned short num = MSG_ReadShort();
	unsigned int i;

	if (msg_badread || !count || count > FASTEVENTS_MAX)
	{
		msg_badread = true;
		return;
	}
	for (i = 0; i < count; i++, num++)
	{
		int len = MSG_ReadByte();
		int start = MSG_GetReadCount();
		if (msg_badread || len > FASTEVENTS_BYTES || start + len > net_message.cursize)
		{
			msg_badread = true;
			return;
		}
		if ((short)(num - cl->netchan.events.lastrun) <= 0)
		{	//a repeat
			MSG_ReadSkip(len);
			continue;
		}
		cl->netchan.events.lastrun = num;	//first, so that nothing can ever run it twice
		SV_ReadQCRequest();
		if (msg_badread || cl->state < cs_connected)
			return;
		if (MSG_GetReadCount() != start + len)
		{	//the sizes don't match, so the rest of the packet is garbage.
			msg_badread = true;
			return;
		}
	}
	cl->netchan.events.needack = true;
}

static double SVFTE_ExecuteClientMove('''),
("			SV_ReadPrydonCursor(&host_client->lastcmd);	//lame...\n			break;\n","			SV_ReadPrydonCursor(&host_client->lastcmd);	//lame...\n			break;\n		case clcfte_fastevents:\n			SV_ReadFastEvents(cl);\n			break;\n"))
ed('server/sv_send.c',("		client->edict->v->goalentity = 0;\n	}\n\n	clientlimit = Netchan_GetMaxUnreliable(&client->netchan);\n","		client->edict->v->goalentity = 0;\n	}\n\n	if (client->netchan.events.needack)\n	{	//if this gets lost then the client repeats its events, and we end up here again.\n		client->netchan.events.needack = false;\n		MSG_WriteByte(&msg, svcfte_fasteventack);\n		MSG_WriteShort(&msg, client->netchan.events.lastrun);\n	}\n\n	clientlimit = Netchan_GetMaxUnreliable(&client->netchan);\n"))
ed('server/pr_cmds.c',("""		if (oldsize == valsize && !memcmp(oldval, value, valsize))
			return 1;	//unchanged

		if (InfoBuf_SetStarBlobKey(&svs.clients[entnum-1].userinfo, key, value, valsize))
""","""		if (oldsize == valsize && !memcmp(oldval, value, valsize))
			return 1;	//unchanged

		if (!strcmp(key, "name") && valsize < sizeof(newname) && oldsize)
		{	//Tremor: names get fixed up (duplicates, markup). when that only gives the name that is there already then leave it alone.
			//gamecode that insists on a name every frame would otherwise have it sent to every player, reliably, every time.
			char fixed[80];
			memcpy(newname, value, valsize);
			newname[valsize] = 0;
			SV_DeDupeName(newname, &svs.clients[entnum-1], fixed, sizeof(fixed));
			if (strlen(fixed) == oldsize && !memcmp(fixed, oldval, oldsize))
				return 1;
		}

		if (InfoBuf_SetStarBlobKey(&svs.clients[entnum-1].userinfo, key, value, valsize))
"""),
("	const char *oldval;\n	size_t oldsize;\n	if (entnum == 0)\n	{	//serverinfo\n		oldval = InfoBuf_BlobForKey(&svs.info, key, &oldsize, NULL);","	const char *oldval;\n	size_t oldsize;\n	char newname[128];\n	if (entnum == 0)\n	{	//serverinfo\n		oldval = InfoBuf_BlobForKey(&svs.info, key, &oldsize, NULL);"))
ed('server/server.h',("void SV_ExtractFromUserinfo (client_t *cl, qboolean verbose);","void SV_DeDupeName(const char *val, client_t *cl, char *newname, size_t newnamesize);\nvoid SV_ExtractFromUserinfo (client_t *cl, qboolean verbose);"))
ed('client/client.h',("void CL_FastEvents_Flush (void);\n","void CL_FastEvents_Flush (void);\nqboolean CL_TransferGoodbye (void);\n"))
ed('client/cl_main.c',
("	qboolean			istransfer;		//ignore the user's desired server (don't change connect.adr).\n","	qboolean			istransfer;		//ignore the user's desired server (don't change connect.adr).\n	double				goodbye;		//Tremor: when the old server dropped us, while the new one has yet to answer.\n"),
("	if (connectinfo.time && realtime - connectinfo.time < 5.0)\n	{\n		if (!connectinfo.clogged)\n			return;\n	}\n","""	if (connectinfo.istransfer && connectinfo.goodbye && realtime - connectinfo.goodbye > 5)
	{	//nope, the new one really doesn't want us.
		connectinfo.goodbye = 0;
		Host_EndGame ("Server disconnected");
	}
	//Tremor: map changes ask again every second at first. one lost packet doesn't need to freeze the player for 5.
	if (connectinfo.time && realtime - connectinfo.time < ((connectinfo.istransfer && connectinfo.tries < 8)?1.0:5.0))
	{
		if (!connectinfo.clogged)
			return;
	}
"""),
("void CL_Transfer(netadr_t *adr)\n{\n","""//the old server dropped us. returns true if that is because we're on our way to another one that has yet to answer (or its answer got lost).
qboolean CL_TransferGoodbye (void)
{
	if (!connectinfo.trying || !connectinfo.istransfer || cls.demoplayback != DPB_NONE || cls.protocol != CP_QUAKEWORLD)
		return false;
	if (!connectinfo.goodbye)
		connectinfo.goodbye = realtime;
	return true;
}
void CL_Transfer(netadr_t *adr)
{
	connectinfo.goodbye = 0;
	connectinfo.qport = 0;
"""),
("""	connectinfo.qport = qport.value;
	if (to->type != NA_LOOPBACK)
		Cvar_SetValue(&qport, (connectinfo.qport+1)&0xffff);
""","""	if (!connectinfo.istransfer || !connectinfo.qport)	//Tremor: keep it when asking again. the answer to an earlier one may still come, and the server would ignore us with another.
	{
		connectinfo.qport = qport.value;
		if (to->type != NA_LOOPBACK)
			Cvar_SetValue(&qport, (connectinfo.qport+1)&0xffff);
	}
"""),
("""void CL_BeginServerReconnect(void)
{
""","""void CL_BeginServerReconnect(void)
{
	if (connectinfo.istransfer)
		connectinfo.numadr = 0;	//Tremor: that is the address of one map's own server, which may be gone. look up the one that the player connected to.
"""))
p=os.path.join(R,'client/cl_parse.c'); s=open(p,'rb').read(); nl=b'\r\n' if b'\r\n' in s else b'\n'
a=b'\t\t\telse if (cls.state == ca_connected)'+nl+b'\t\t\t{'+nl+b'\t\t\t\tHost_EndGame ("Server disconnected\\n");'
assert s.count(a)==1,s.count(a)
s=s.replace(a,b'\t\t\telse if (CL_TransferGoodbye())'+nl+b'\t\t\t\t;\t//Tremor: still waiting for the server that we were sent to. it gets a few seconds.'+nl+a); open(p,'wb').write(s)
ed('server/sv_main.c',("""				else
					Con_TPrintf("%s:dup connect\\n", NET_AdrToString (adrbuf, sizeof(adrbuf), &info->adr));
""","""				else
				{
					Con_TPrintf("%s:dup connect\\n", NET_AdrToString (adrbuf, sizeof(adrbuf), &info->adr));
					//Tremor: it wouldn't ask again if it had seen our answer. nothing came from it over the channel either, so say it again.
					if (info->protocol == SCP_QUAKEWORLD && !cl->netchan.incoming_sequence)
					{
						cl->netchan.qport = info->qport;	//it uses the one it sent last.
						SV_AcceptMessage (cl);
					}
				}
"""))
