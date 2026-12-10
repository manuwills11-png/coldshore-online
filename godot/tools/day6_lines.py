# Part One, "Day Six": every spoken line, by id. Lines that already exist in the web game's recordings are reused as-is;
# new lines are voiced with Kokoro using the same voice for each character. YOU lines are recorded once per player look.
#   python3 tools/day6_lines.py      -> assets/vo/*.mp3 and story/lines.json
import base64, gzip, hashlib, json, os, subprocess, sys

ROOT = os.path.join(os.path.dirname(__file__), '..')
OUT = os.path.join(ROOT, 'assets', 'vo'); os.makedirs(OUT, exist_ok=True)
WEB = '/home/claude/cs3d'
LOOKS = ['PM1', 'PM2', 'PF1', 'PF2']

L = [
 # --- the drive
 ('p_hart', 'HART', 'This is Colonel Hart, Calder County Cordon. The county is under federal quarantine. Remain in your homes. Do not approach the cordon line.'),
 ('p_sam', 'SAM', "Hey, it's me. If you get this, do not come to the county. Please. They told us it was a ventilation fault at work. It isn't. I'm leaving something for you at the clinic in Greywater..."),
 ('p_pickup', 'YOU', 'Come on, Sam. Pick up.'),
 ('p_woman', 'YOU', "Is she... hey! Hey, are you okay?"),
 ('p_getup', 'YOU', 'Okay. Okay. Get up.'),
 ('p_glove', 'YOU', 'Four rounds. Make them count.'),
 ('p_after', 'YOU', 'She was waving me down. She was asking for help.'),
 ('p_light', 'YOU', "Somebody's signalling."),
 # --- Eli
 ('e_door', 'ELI', "Whoa, whoa! Don't shoot! You're not one of them. You're... talking. Okay. Okay."),
 ('e_inside', 'ELI', 'Over here. Into the light. Keep your voice down, they hear everything at night.'),
 ('e_name', 'ELI', "I'm Eli. I fix cars at Marsh Auto. Fixed. I saw your crash from the window. That was a really bad crash."),
 ('e_bg_mechanic', 'ELI', "Wait, you're a mechanic? Thank God. Somebody who knows what a starter motor is."),
 ('e_bg_paramedic', 'ELI', "You're a paramedic? Good. Stay close. I'm bad with blood. Which is a problem now."),
 ('e_bg_cop', 'ELI', "You're a cop? Were. Okay. Just... please don't arrest me. I took the batteries from the hardware store."),
 ('e_bg_hunter', 'ELI', 'You can track? Good. They hunt by sound. Out there, quiet keeps you alive.'),
 ('e_c_sam', 'YOU', "I'm looking for my sibling. Sam. Sam works for Halden."),
 ('e_c_why', 'YOU', 'Why were you signalling?'),
 ('e_r_sam', 'ELI', 'Halden? The lab up north? Their trucks came through every night. Nobody who went near that checkpoint came back.'),
 ('e_r_why', 'ELI', "Morse code. Grandpa taught me. S, O, S. You're the first thing that answered that wasn't... them."),
 ('e_thump', 'ELI', "That's... that's my grandpa."),
 ('e_bit', 'ELI', 'He got bit on Tuesday. Out by the mailbox. He told me what to do when it happened. He made me promise.'),
 ('e_cant', 'ELI', "I tied him to the bed. I've been standing at that door for two days. I can't. I can't do it."),
 ('e_c_me', 'YOU', "I'll do it. Wait in the kitchen."),
 ('e_c_him', 'YOU', "He asked you, Eli. Not me. I'll be right here."),
 ('e_name_w', 'ELI', "His name's Walter. Just... say his name. Okay?"),
 ('e_night_w', 'YOU', 'Goodnight, Walter.'),
 ('e_yeah', 'ELI', 'Yeah. Yeah, he did.'),
 ('e_after', 'ELI', "He'd have liked you. He liked anyone who could fix a radiator."),
 ('e_wait', 'ELI', "We should wait for light. They're slower in the day. Mostly."),
 # --- dawn
 ('d_plan', 'ELI', "The cordon's west, at Checkpoint Bravo. If anyone knows where Sam went, it's the soldiers. Or the clinic. Everybody ends up at the clinic."),
 ('d_low', 'ELI', 'Stay low. We go around them.'),
 ('d_lot', 'ELI', "That's a lot of them. That's a LOT of them!"),
 ('t_e1', 'ELI', 'My boss at the shop drank tap water every morning. Said bottled water was a scam.'),
 ('t_e2', 'ELI', "When this is over I'm opening a garage somewhere with no water supply."),
 ('t_e3', 'ELI', 'Lights are still on. Who keeps the lights on during an apocalypse?'),
 ('t_e4', 'ELI', "Do you think they know what they're doing? The zombies, I mean. Like, in there."),
 ('t_e5', 'ELI', 'I keep thinking about that.'),
 # --- Checkpoint Bravo
 ('b_shots', 'ELI', "Gunshots. That's the checkpoint."),
 ('b_kes1', 'KES', "Exposure protocol. Anyone who's been inside the line is a carrier. On your knees."),
 ('b_tom1', 'TOM', "We're not sick! Look at her. She's nine years old. Please!"),
 ('b_kes2', 'KES', 'Sergeant. Your weapon.'),
 ('b_rey1', 'REY', "Sir, they're not showing symptoms."),
 ('b_kes3', 'KES', "I didn't ask what they're showing. I gave you an order."),
 ('b_rey2', 'REY', 'No, sir.'),
 ('b_kes4', 'KES', "Then I'll do it myself."),
 ('b_mia', 'MIA', 'Daddy!'),
 ('b_sol', 'SOL', 'Jesus, Reyes! What did you do?!'),
 ('b_go', 'REY', 'Get your girl to the clinic! Go! Now!'),
 ('b_hold', 'REY', 'Hear that? The generator draws them. Here they come. Hold this line with me for sixty seconds, then we roll.'),
 ('b_last', 'REY', 'That was the last wave. Finish the stragglers!'),
 ('b_sgt', 'REY', 'Sergeant Luis Reyes. Used to be Cordon. They ordered us to fire on anyone crossing the line. Sick or not. I said no.'),
 ('b_des', 'ELI', 'So you are a deserter.'),
 ('b_con', 'REY', "I'm a conscience. Different paperwork."),
 ('b_c_sam', 'YOU', 'My sibling worked at Halden. Station Nine.'),
 ('b_c_shot', 'YOU', 'You shot your own officer.'),
 ('b_r_sam', 'REY', 'Halden. Their convoys came through here every night. Biological samples, the manifest said. Loaded going north. Empty coming back.'),
 ('b_r_shot', 'REY', "He was going to shoot a nine year old. I'll answer for it. Just not to him."),
 ('b_gun', 'REY', "Here. Take the twelve gauge. Rack it after every shot, aim for the chest. You'll be fine."),
 ('b_clinic', 'REY', "Greywater Clinic is just south. If anyone knows where your sibling went, it's the nurse who stayed."),
 ('b_bleed', 'REY', "And that man was bleeding. Let's move."),
 # --- the clinic
 ('c_power', 'ELI', "The power's out. Since when is the clinic's power out?"),
 ('c_lights', 'REY', 'Flashlights. Stay tight.'),
 ('c_june1', 'JUN', 'Stop right there. Are any of you bitten? Show me your hands. All of you.'),
 ('c_june2', 'JUN', "Okay. I'm June. June Park. I'm a nurse. When they evacuated the staff, I stayed. Someone had to."),
 ('c_june3', 'JUN', "The man who came in with the little girl. He's in the back. He's been bitten."),
 ('c_tom1', 'TOM', "You're the one from the checkpoint. Thank you. For her."),
 ('c_tom2', 'TOM', "Her mother's sister runs the harbor. Dara. Dara Okoye. Take her to Dara. Please. I won't... I won't be here."),
 ('c_c_prom', 'YOU', "I'll get her there. I promise."),
 ('c_c_hang', 'YOU', 'You can tell her yourself. Hang on.'),
 ('c_tom_ty', 'TOM', 'Thank you.'),
 ('c_tom_no', 'TOM', "We both know I can't."),
 ('c_sam1', 'JUN', "Sam was here three days ago. Brought me water filters. Asked me to hold onto something for family. You have Sam's eyes."),
 ('c_sam2', 'JUN', "Sam's badge, and a note. Sam said if family came, go to Dara at the Harbor Union."),
 ('c_dara', 'REY', 'Dara Okoye. Runs the docks. Tough as the pilings.'),
 ('c_tape', 'SAM', "If you're hearing this, you came anyway. Of course you did. It's in the water. Halden put it in the reservoir, and I can prove it. Find Dara. I'll find you."),
 ('c_mia1', 'MIA', "Daddy, you said we'd go see the boats."),
 ('c_tom3', 'TOM', "You're gonna see them, bug. You're gonna see all of them. Go with them now. Be brave for me."),
 ('c_mia2', 'MIA', 'Okay.'),
 ('c_stay', 'JUN', "I'll stay with him. Take her outside. I'll be right behind you."),
 ('c_quiet', 'JUN', "He went quiet. He wasn't afraid."),
 ('c_join', 'JUN', "I'm coming with you. You're gonna need someone who can stitch."),
 # --- dusk
 ('k_hour', 'ELI', "Harbor's an hour on foot. Longer with the dead out."),
 ('k_aunt', 'MIA', 'Is my aunt nice?'),
 ('k_pier', 'REY', 'She once threw me off a pier. So, yes.'),
 ('k_hold', 'YOU', "Hold on, Sam. We're coming."),
 # --- combat and companion barks
 ('x_e_nice', 'ELI', 'Nice shot!'), ('x_e_got', 'ELI', 'Got one!'), ('x_e_hit', 'ELI', "I'm hit! I'm hit!"), ('x_e_help', 'ELI', "Help! I can't get up!"), ('x_e_ty', 'ELI', 'Thanks. I owe you. Again.'),
 ('x_r_down', 'REY', 'Target down.'), ('x_r_good', 'REY', 'Good kill.'), ('x_r_here', 'REY', 'Here they come. Pick your shots!'), ('x_r_hurt', 'REY', "I'm down! Watch your six!"), ('x_r_multi', 'REY', 'Contacts, multiple! Fall back on me!'),
 ('x_j_done', 'JUN', "That one's done."), ('x_j_hurt', 'JUN', "I'm hurt! Somebody!"), ('x_j_heal', 'JUN', 'Hold still. This is going to sting.'), ('x_j_healed', 'JUN', "There. You'll live. Don't make me do that again."), ('x_j_move', 'JUN', 'Keep moving.'),
]

VOICES = {'ELI': ('am_puck', 1.04), 'JUN': ('af_sarah', .97), 'SAM': ('am_michael', 1.0), 'HART': ('am_fenrir', 1.02),
          'REY': ('B:am_onyx:.55:am_fenrir:.45', .95), 'MIA': ('af_sky', 1.12), 'TOM': ('am_adam', .96), 'KES': ('bm_lewis', .95), 'SOL': ('am_liam', 1.05),
          'YOU_PM1': ('B:am_michael:.5:am_puck:.5', 1.0), 'YOU_PM2': ('B:am_fenrir:.55:am_eric:.45', .97), 'YOU_PF1': ('af_bella', 1.0), 'YOU_PF2': ('B:af_nicole:.5:af_kore:.5', 1.0)}

def load_web():
    have = {}
    for f in ['vo', 'vo2', 'vo3', 'vo4', 'vo5'] + ['vo_' + l for l in LOOKS]:
        p = os.path.join(WEB, f + '.jsz')
        if os.path.exists(p): have.update(json.loads(gzip.decompress(open(p, 'rb').read())))
    return have

_k = None
def tts(who, text, path):
    global _k
    import numpy as np, soundfile as sf
    if _k is None:
        from kokoro_onnx import Kokoro
        _k = Kokoro('/tmp/tts/model/kokoro-v1.0.int8.onnx', '/tmp/tts/model/voices-v1.0.bin')
    v, sp = VOICES[who]
    if v.startswith('B:'):
        a = v.split(':'); v = sum(float(a[i + 1]) * _k.get_voice_style(a[i]) for i in range(1, len(a), 2)).astype(np.float32); lang = 'en-us'
    else: lang = 'en-gb' if v.startswith('b') else 'en-us'
    s, sr = _k.create(text, voice=v, speed=sp, lang=lang)
    a = np.abs(s); nz = np.where(a > 0.01)[0]
    if len(nz): s = s[max(0, nz[0] - 1200):min(len(s), nz[-1] + 3000)]
    wav = path[:-4] + '.wav'; sf.write(wav, s, sr)
    subprocess.run(['ffmpeg', '-y', '-loglevel', 'error', '-i', wav, '-codec:a', 'libmp3lame', '-q:a', '5', path], check=True); os.remove(wav)

def main():
    have = load_web(); index = {}; made = reused = 0
    for lid, who, text in L:
        targets = [(f'YOU_{l}', f'{lid}_{l}.mp3') for l in LOOKS] if who == 'YOU' else [(who, f'{lid}.mp3')]
        for spk, fn in targets:
            path = os.path.join(OUT, fn); key = f'{spk}|{text}'
            if not os.path.exists(path):
                if key in have:
                    open(path, 'wb').write(base64.b64decode(have[key])); reused += 1
                else:
                    tts(spk, text, path); made += 1; print('voiced', fn, flush=True)
        index[lid] = {'s': who, 't': text}
    os.makedirs(os.path.join(ROOT, 'story'), exist_ok=True)
    json.dump(index, open(os.path.join(ROOT, 'story', 'lines.json'), 'w'), indent=0)
    print('lines', len(L), 'reused', reused, 'voiced', made)

if __name__ == '__main__': main()
