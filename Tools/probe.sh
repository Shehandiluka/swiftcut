U=https://swiftakuru-chat.shehandsandeep.workers.dev/v1/app; ID=$(cat /proc/sys/kernel/random/uuid)
ask() { python3 - "$1" "$2" "$ID" <<'P'
import json,sys,urllib.request
b=json.loads(sys.argv[2]); b["installId"]=sys.argv[3]
r=urllib.request.Request("https://swiftakuru-chat.shehandsandeep.workers.dev/v1/app/"+sys.argv[1],json.dumps(b).encode(),{"content-type":"application/json","user-agent":"SwiftCut"})
try: print(sys.argv[1], urllib.request.urlopen(r,timeout=60).read().decode())
except urllib.error.HTTPError as e: print(sys.argv[1], e.code, e.read().decode()[:300])
P
}
ask translate '{"text":"අද අපි ආවේ\nකඳුකරේ බලන්න\nහරිම ලස්සනයි මේ පැත්ත","target":"en","targetName":"English"}'
ask translate '{"text":"අද අපි ආවේ\nකඳුකරේ බලන්න\nහරිම ලස්සනයි මේ පැත්ත","target":"ta","targetName":"Tamil"}'
ask ai '{"action":"ask","text":"You control a video editor. Turn the request into commands, one per line, and write nothing else. Commands: speed <0.25-4> | volume <0-200> | music <0-200> | filter <moody|golden|mono|vivid> | silence | captions | text <words> | trimstart <seconds> | trimend <seconds>. If nothing fits write: none.\nRequest: මේ වීඩියෝ එක ටිකක් වේගවත් කරලා සින්දුවේ සද්දෙ භාගයක් අඩු කරන්න, කළු සුදු කරන්නත් ඕනේ"}'
ask ai '{"action":"ask","text":"Write a short Sinhala video ad in everyday spoken Sinhala for a small Sri Lankan shop. Write exactly four lines and nothing else: a hook of at most 4 words; what is good about it, at most 6 words; a reason to buy today, at most 5 words; a call to action, at most 5 words. No emojis, no numbering, do not invent prices or facts.\nProduct: අතින් මහපු කපු ගවුම්\nShop: නිල්මිණී Fashion"}'
