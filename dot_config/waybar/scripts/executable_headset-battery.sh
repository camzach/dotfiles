#!/usr/bin/env bash
# Outputs waybar custom module JSON for headset battery via headsetcontrol.

json=$(headsetcontrol -b --output json 2>/dev/null)

if [[ -z "$json" ]]; then
	echo ""
	exit 0
fi

status=$(echo "$json" | python3 -c "import sys,json; d=json.load(sys.stdin)['devices'][0]; print(d.get('battery',{}).get('status','BATTERY_UNAVAILABLE'))" 2>/dev/null)
level=$(echo "$json" | python3 -c "import sys,json; d=json.load(sys.stdin)['devices'][0]; print(d.get('battery',{}).get('level',-1))" 2>/dev/null)

if [[ "$status" != "BATTERY_AVAILABLE" ]]; then
	echo ""
	exit 0
fi

# Icons indexed by floor(level/10), clamped to [0,10]
icons=("󰢜" "󰂆" "󰂆" "󰂇" "󰂈" "󰢝" "󰂉" "󰢞" "󰂊" "󰥆" "󰂅")
icon="${icons[$(( level / 10 ))]}"

css_class="normal"
((level <= 20)) && css_class="low"
((level <= 10)) && css_class="critical"

device=$(echo "$json" | python3 -c "import sys,json; print(json.load(sys.stdin)['devices'][0]['device'])" 2>/dev/null)
echo "{\"text\": \"󰋋 $icon $level%\", \"tooltip\": \"$device — $level%\", \"class\": \"$css_class\"}"
