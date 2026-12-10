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
 ('k_hour', 'ELI', "Harbor's at the end of Main Street. Stay off the open road. Sound carries down there."),
 ('k_aunt', 'MIA', 'Is my aunt nice?'),
 ('k_pier', 'REY', 'She once threw me off a pier. So, yes.'),
 ('k_hold', 'YOU', "Hold on, Sam. We're coming."),
 # --- combat and companion barks
 ('x_e_nice', 'ELI', 'Nice shot!'), ('x_e_got', 'ELI', 'Got one!'), ('x_e_hit', 'ELI', "I'm hit! I'm hit!"), ('x_e_help', 'ELI', "Help! I can't get up!"), ('x_e_ty', 'ELI', 'Thanks. I owe you. Again.'),
 ('x_r_down', 'REY', 'Target down.'), ('x_r_good', 'REY', 'Good kill.'), ('x_r_here', 'REY', 'Here they come. Pick your shots!'), ('x_r_hurt', 'REY', "I'm down! Watch your six!"), ('x_r_multi', 'REY', 'Contacts, multiple! Fall back on me!'),
 ('x_j_done', 'JUN', "That one's done."), ('x_j_hurt', 'JUN', "I'm hurt! Somebody!"), ('x_j_heal', 'JUN', 'Hold still. This is going to sting.'), ('x_j_healed', 'JUN', "There. You'll live. Don't make me do that again."), ('x_j_move', 'JUN', 'Keep moving.'),
# ================= PART TWO: THE HARBOR =================
 # --- the gate
 ('h_lights', 'ELI', 'Floodlights. Somebody down there has diesel.'),
 ('h_grd1', 'GRD', 'Stop right there! Hands where I can see them! Nobody moves!'),
 ('h_grd2', 'GRD', 'Get Dara. Now!'),
 ('h_dar1', 'DAR', "That's far enough. Reyes? Luis Reyes, in my harbor? Last time I saw you, you had a rifle pointed at my boats."),
 ('h_rey1', 'REY', "I'm not here as a soldier, Dara. Look who I brought you."),
 ('h_mia1', 'MIA', 'Aunt Dara?'),
 ('h_dar2', 'DAR', "Mia? Mia. Oh, sweetheart, come here. Where's your dad? Where's Tom?"),
 ('h_jun1', 'JUN', "He was bitten at the clinic. He held on long enough to know she was safe. I'm so sorry."),
 ('h_c_prom', 'YOU', 'I promised him I would get her to you.'),
 ('h_c_ask', 'YOU', 'He asked us to bring her here. So we did.'),
 ('h_dar3', 'DAR', 'Open the gate. ...I said open it!'),
 # --- inside, walking
 ('h_walk1', 'DAR', "So here's where we are. Forty-odd people, one working generator, and a fence made of shipping pallets."),
 ('h_walk2', 'DAR', 'Dockworkers, fishermen, two schoolteachers and a dentist. We vote on everything. Even dinner. Especially dinner.'),
 ('h_eli_wall', 'ELI', "I never thought I'd be this happy to see a wall."),
 ('h_sam1', 'DAR', "And you must be Sam's sibling. Same stubborn face. Sam came through here. Swore they'd bring proof. Halden's dosing records. Proof the water was poisoned on purpose."),
 ('h_c_where', 'YOU', 'Where is Sam now?'),
 ('h_c_trust', 'YOU', 'Why should I trust you?'),
 ('h_r_where', 'DAR', "North. Station Nine. Sam wouldn't wait for me, and I couldn't walk away from forty people to follow."),
 ('h_r_trust', 'DAR', "Because I'm the only one here who wants everybody to know what happened. Hart wants it quiet. Halden wants it buried."),
 ('h_air', 'DAR', 'With that proof, we go on the air from the lighthouse. Every network, up and down the coast. Except my transmitter\'s dead. The crystal cracked.'),
 ('h_kcld', 'DAR', "Try KCLD Radio, up in Pine Ridge. They'll have a spare in the broadcast room. It's a long drive east, I won't lie to you. Bring it back and you've got the whole Union behind you."),
 ('h_tank', 'DAR', "But not tonight. The generator's on its last tank, and those lights are the only thing keeping the dead off my walls."),
 ('h_bowser', 'REY', "Bravo had a fuel bowser behind the generator. It was full when I walked off that line."),
 ('h_truck', 'ELI', "There's a pickup on Main Street, just past the gate. Give me two minutes and a screwdriver."),
 ('h_loud', 'DAR', 'Then be fast, and be loud on the way out.'),
 ('h_stay', 'JUN', "Mia stays with me. Go. And come back, all three of you."),
 # --- the fuel run
 ('f_drive', 'ELI', "Keep it under sixty in town. Anything over that and you're wearing the windshield."),
 ('f_lot', 'REY', "Bravo. Bowser's behind the generator. Kill the lights, they'll see us for a mile."),
 ('f_pump', 'REY', "Pump's loud. Company's coming. Make it quick."),
 ('f_more', 'ELI', "One more! They're coming over the barricade!"),
 ('f_go', 'ELI', "That's all she'll hold. Go, go, go!"),
 ('f_ram', 'REY', "Don't slow down. Go through them."),
 ('f_gate', 'REY', 'Open the gate! Open the gate!'),
 ('f_back', 'DAR', "You brought half the county home with you. ...Kill the engine. Everybody quiet. They'll lose interest by midnight. Probably."),
 ('f_gen', 'ELI', "Tank's in. She'll run till morning. Probably. Everything's probably today."),
 # --- the fire
 ('n_eli', 'ELI', "Walter would've liked it here. He liked anywhere with a decent toolbox and people who argue."),
 ('n_rey', 'REY', "Dara Okoye. Runs the docks. Tough as the pilings."),
 ('n_rey2', 'REY', "She'll forgive me or she won't. Either way I'm on her wall tonight."),
 ('n_jun', 'JUN', "Mia's asleep in the medical tent. First time since the clinic. I'm not moving her for anything short of the sea coming over the wall."),
 ('n_teo', 'TEO', "Teo. Night watch. Sam fixed my radio once, didn't even ask. Anything you need, you come find me."),
 ('n_find', 'ELI', "Dara went down the pier. For what it's worth, I think she wants company. Don't tell her I said that."),
 ('n_dar1', 'DAR', "My father ran this dock for thirty years. I got the dock, his temper, and his terrible singing voice."),
 ('n_c_sing', 'YOU', 'Go on, then. Sing something.'),
 ('n_c_tom', 'YOU', 'I am sorry about Tom.'),
 ('n_r_sing', 'DAR', "The tide comes in, and the tide goes out. ...That's the whole song. He only knew the first line. So do I."),
 ('n_r_tom', 'DAR', "He was the good one. He'd have told me to stop standing on a pier feeling sorry for myself. So. Thank you. For her."),
 ('n_dar2', 'DAR', "Sam stood right there, where you are standing. Same stubborn jaw."),
 ('n_siren', 'TEO', "North wall! They're at the north wall! All of them!"),
 ('n_all', 'DAR', 'This is it. Everybody on the fence. Everybody.'),
 # --- the siege
 ('s_thin', 'DAR', "We're thin. Very thin. Make every shot count."),
 ('s_gate', 'REY', "They're coming through the gate! Hold the gap!"),
 ('s_dark', 'DAR', 'The generator just died and the fence lights with it. The dead love the dark. Get it running!'),
 ('s_gen', 'ELI', "Fuel line's knocked loose. Prime it! Hold the bulb till it catches!"),
 ('s_lit', 'ELI', "Lights! We've got lights!"),
 ('s_teo', 'TEO', "I'm bit. I'm... Dara. Dara, I'm bit."),
 ('s_teo2', 'DAR', "I know. I know, Teo. Close your eyes."),
 ('s_last', 'REY', "That's the last of them. Check the walls. Count heads."),
 # --- dawn
 ('w_cost', 'DAR', "We lost Teo and old Margaret on the north fence. We held. It cost us. It always costs."),
 ('w_dar', 'DAR', "You were Cordon, Luis. You stood on that line while they burned the ferry."),
 ('w_rey', 'REY', "Orders, Dara. I stopped taking them."),
 ('w_dar2', 'DAR', '...Good. Stay stopped.'),
 ('w_tide', 'DAR', 'Tide is turning. Good sign. Good for something, anyway.'),
 ('w_mia', 'MIA', 'Are you coming back? Teo said everyone comes back. Then he didn\'t.'),
 ('w_c_yes', 'YOU', "I'm coming back. Keep the light on for me."),
 ('w_c_try', 'YOU', "I'll try, Mia. That's the honest answer."),
 ('w_bye', 'DAR', "Morning. The harbor's still here. So am I. You still owe me a proper goodbye, so don't you dare get eaten."),
 ('w_go', 'YOU', "Pine Ridge, then. We'll bring your crystal back."),
 ('w_truth', 'DAR', 'Then the truth has a chance. Go.'),
]

VOICES = {'ELI': ('am_puck', 1.04), 'JUN': ('af_sarah', .97), 'SAM': ('am_michael', 1.0), 'HART': ('am_fenrir', 1.02),
          'REY': ('B:am_onyx:.55:am_fenrir:.45', .95), 'MIA': ('af_sky', 1.12), 'TOM': ('am_adam', .96), 'KES': ('bm_lewis', .95), 'SOL': ('am_liam', 1.05), 'DAR': ('bf_emma', 1.0), 'GRD': ('bm_daniel', 1.0), 'TEO': ('am_echo', 1.02),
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
