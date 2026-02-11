try:
    with open("full_chain_log.txt", "r", encoding="utf-16") as f:
        for line in f:
            if "Error" in line or "Bests" in line:
                print(line.strip())
except:
    try:
        with open("full_chain_log.txt", "r", encoding="utf-8") as f:
             for line in f:
                if "Error" in line or "Bests" in line:
                    print(line.strip())
    except: pass
