-- Blueprint CAD for CC:Tweaked
-- Version 1.0 | 2D terminal drawing editor + save/load + protected Rednet transfer
-- Works on a normal CC:Tweaked computer with a modem for network transfer.

local APP_NAME = "BLUEPRINT CAD"
local VERSION = 1
local DATA_DIR = "blueprints"
local PROTOCOL = "blueprint_cad_v1"
local BLANK = "."
local INK = "#"
local ALLOWED_SUFFIX = { ["Ю"] = true, ["С"] = true, ["В"] = true, ["З"] = true }
local MAX_WIDTH, MAX_HEIGHT = 48, 16

-- -----------------------------------------------------------------------------
-- General helpers
-- -----------------------------------------------------------------------------

local function clearScreen()
    term.setBackgroundColor(colors.black)
    term.setTextColor(colors.white)
    term.clear()
    term.setCursorPos(1, 1)
end

local function pause(message)
    print("")
    print(message or "Нажми любую клавишу...")
    os.pullEvent("key")
end

local function ask(prompt, mask)
    term.write(prompt)
    if mask then return read("*") end
    return read()
end

local function validName(name)
    if type(name) ~= "string" then return false end
    local n1, n2, n3, suffix = name:match("^ГОСТ (%d%d) (%d%d) (%d%d) (.+)$")
    return n1 ~= nil and n2 ~= nil and n3 ~= nil and ALLOWED_SUFFIX[suffix] == true
end

local function cloneCells(cells)
    local copy = {}
    for y = 1, #cells do
        copy[y] = {}
        for x = 1, #cells[y] do copy[y][x] = cells[y][x] end
    end
    return copy
end

local function blankCells(width, height)
    local cells = {}
    for y = 1, height do
        cells[y] = {}
        for x = 1, width do cells[y][x] = BLANK end
    end
    return cells
end

local function cellsToStrings(cells)
    local rows = {}
    for y = 1, #cells do rows[y] = table.concat(cells[y]) end
    return rows
end

local function stringsToCells(rows, width, height)
    local cells = {}
    for y = 1, height do
        cells[y] = {}
        local row = rows[y]
        for x = 1, width do
            local ch = row:sub(x, x)
            if ch == INK then cells[y][x] = INK else cells[y][x] = BLANK end
        end
    end
    return cells
end

local function drawingPath(name)
    return DATA_DIR .. "/" .. name .. ".cad"
end

local function validateDrawing(d)
    if type(d) ~= "table" or d.version ~= VERSION then return false end
    if not validName(d.name) then return false end
    if type(d.width) ~= "number" or type(d.height) ~= "number" then return false end
    if d.width < 1 or d.width > MAX_WIDTH or d.height < 1 or d.height > MAX_HEIGHT then return false end
    if d.width ~= math.floor(d.width) or d.height ~= math.floor(d.height) then return false end
    if type(d.rows) ~= "table" or #d.rows ~= d.height then return false end
    for y = 1, d.height do
        if type(d.rows[y]) ~= "string" or #d.rows[y] ~= d.width then return false end
        if d.rows[y]:find("[^%.#]") then return false end
    end
    return true
end

local function saveDrawing(d)
    fs.makeDir(DATA_DIR)
    local path = drawingPath(d.name)
    local temp = path .. ".tmp"
    local handle = fs.open(temp, "w")
    if not handle then return false, "Не удалось открыть файл для записи." end
    local ok, serialized = pcall(textutils.serialize, d)
    if not ok then
        handle.close()
        if fs.exists(temp) then fs.delete(temp) end
        return false, "Ошибка сериализации чертежа." 
    end
    handle.write(serialized)
    handle.close()
    if fs.exists(path) then fs.delete(path) end
    fs.move(temp, path)
    return true
end

local function loadDrawing(path)
    if not fs.exists(path) then return nil, "Файл не найден." end
    local handle = fs.open(path, "r")
    if not handle then return nil, "Не удалось открыть файл." end
    local raw = handle.readAll()
    handle.close()
    local ok, data = pcall(textutils.unserialize, raw)
    if not ok or not validateDrawing(data) then return nil, "Файл повреждён или имеет неизвестный формат." end
    return data
end

local function listDrawings()
    fs.makeDir(DATA_DIR)
    local files = fs.list(DATA_DIR)
    local drawings = {}
    for _, file in ipairs(files) do
        if file:sub(-4) == ".cad" then
            local path = DATA_DIR .. "/" .. file
            local data = loadDrawing(path)
            if data then
                drawings[#drawings + 1] = { name = data.name, path = path }
            end
        end
    end
    table.sort(drawings, function(a, b) return a.name < b.name end)
    return drawings
end

local function makeDrawing(name, width, height)
    local d = {
        version = VERSION,
        name = name,
        width = width,
        height = height,
        rows = cellsToStrings(blankCells(width, height)),
        created = os.epoch and os.epoch("utc") or 0,
    }
    return d
end

local function chooseDrawing()
    local drawings = listDrawings()
    if #drawings == 0 then
        print("Пока нет сохранённых чертежей.")
        pause()
        return nil
    end

    print("Сохранённые чертежи:")
    for i, d in ipairs(drawings) do print(i .. ") " .. d.name) end
    print("0) Назад")
    local index = tonumber(ask("Номер: "))
    if not index or index == 0 then return nil end
    if index < 1 or index > #drawings or index ~= math.floor(index) then
        print("Неверный номер.")
        pause()
        return nil
    end
    return drawings[index]
end

-- -----------------------------------------------------------------------------
-- Drawing algorithms
-- -----------------------------------------------------------------------------

local function setPixel(cells, x, y, value)
    local h = #cells
    local w = #cells[1]
    if x >= 1 and x <= w and y >= 1 and y <= h then
        cells[y][x] = value or INK
    end
end

local function drawLine(cells, x0, y0, x1, y1, value)
    local dx = math.abs(x1 - x0)
    local sx = x0 < x1 and 1 or -1
    local dy = -math.abs(y1 - y0)
    local sy = y0 < y1 and 1 or -1
    local err = dx + dy
    while true do
        setPixel(cells, x0, y0, value)
        if x0 == x1 and y0 == y1 then break end
        local e2 = 2 * err
        if e2 >= dy then err = err + dy; x0 = x0 + sx end
        if e2 <= dx then err = err + dx; y0 = y0 + sy end
    end
end

local function drawRectangle(cells, x0, y0, x1, y1, filled)
    local left, right = math.min(x0, x1), math.max(x0, x1)
    local top, bottom = math.min(y0, y1), math.max(y0, y1)
    if filled then
        for y = top, bottom do
            for x = left, right do setPixel(cells, x, y) end
        end
    else
        drawLine(cells, left, top, right, top)
        drawLine(cells, left, bottom, right, bottom)
        drawLine(cells, left, top, left, bottom)
        drawLine(cells, right, top, right, bottom)
    end
end

local function drawCircle(cells, cx, cy, xEdge, yEdge)
    local radius = math.floor(math.sqrt((xEdge - cx) ^ 2 + (yEdge - cy) ^ 2) + 0.5)
    local x, y, err = radius, 0, 1 - radius
    while x >= y do
        setPixel(cells, cx + x, cy + y)
        setPixel(cells, cx + y, cy + x)
        setPixel(cells, cx - y, cy + x)
        setPixel(cells, cx - x, cy + y)
        setPixel(cells, cx - x, cy - y)
        setPixel(cells, cx - y, cy - x)
        setPixel(cells, cx + y, cy - x)
        setPixel(cells, cx + x, cy - y)
        y = y + 1
        if err < 0 then
            err = err + 2 * y + 1
        else
            x = x - 1
            err = err + 2 * (y - x) + 1
        end
    end
end

-- -----------------------------------------------------------------------------
-- Terminal editor
-- -----------------------------------------------------------------------------

local function renderEditor(d, cells, cursorX, cursorY, status, tool, anchor)
    local sw, sh = term.getSize()
    clearScreen()
    term.setCursorPos(1, 1)
    term.write(APP_NAME .. " | " .. d.name)
    term.setCursorPos(1, 2)
    term.write("Стрелки: курсор | Enter: точка/второй угол")

    for y = 1, d.height do
        term.setCursorPos(2, y + 2)
        term.write(table.concat(cells[y]))
    end

    -- Mark the cursor without changing the saved drawing.
    term.setCursorPos(cursorX + 1, cursorY + 2)
    term.setTextColor(colors.yellow)
    term.write("@")
    term.setTextColor(colors.white)

    term.setCursorPos(1, sh - 2)
    term.write("P точка L линия R рамка F заливка C круг")
    term.setCursorPos(1, sh - 1)
    term.write("E стереть X очистить Z отмена S сохранить Q выход")
    term.setCursorPos(1, sh)
    local message = status or "Готово."
    if tool then
        if anchor then message = "Укажи вторую точку для " .. tool .. ". Enter — готово." end
    end
    term.write(message)
end

local function editDrawing(d)
    local sw, sh = term.getSize()
    local width = math.min(d.width, math.max(8, math.min(MAX_WIDTH, sw - 3)))
    local height = math.min(d.height, math.max(5, math.min(MAX_HEIGHT, sh - 6)))
    if width ~= d.width or height ~= d.height then
        print("Размер чертежа больше текущего экрана.")
        print("Обрезать рабочую область до " .. width .. "x" .. height .. "? (y/n)")
        if ask(""):lower() ~= "y" then return end
        local trimmed = blankCells(width, height)
        local old = stringsToCells(d.rows, d.width, d.height)
        for y = 1, height do
            for x = 1, width do trimmed[y][x] = old[y][x] end
        end
        d.width, d.height = width, height
        d.rows = cellsToStrings(trimmed)
    end

    local cells = stringsToCells(d.rows, d.width, d.height)
    local cursorX, cursorY = 1, 1
    local tool, anchor, status = nil, nil, "P точка | L линия | R рамка | F заливка | C круг"
    local undo = {}
    local dirty = false

    local function remember()
        undo[#undo + 1] = cloneCells(cells)
        if #undo > 20 then table.remove(undo, 1) end
    end

    local function saveCurrent()
        d.rows = cellsToStrings(cells)
        local ok, err = saveDrawing(d)
        if ok then dirty = false; status = "Сохранено: " .. d.name; return true
        else status = err or "Ошибка сохранения."; return false end
    end

    while true do
        renderEditor(d, cells, cursorX, cursorY, status, tool, anchor)
        local event, value = os.pullEvent()
        if event == "key" then
            if value == keys.left then cursorX = math.max(1, cursorX - 1)
            elseif value == keys.right then cursorX = math.min(d.width, cursorX + 1)
            elseif value == keys.up then cursorY = math.max(1, cursorY - 1)
            elseif value == keys.down then cursorY = math.min(d.height, cursorY + 1)
            elseif value == keys.enter then
                if tool then
                    if not anchor then
                        anchor = { x = cursorX, y = cursorY }
                        status = "Перемести курсор и нажми Enter ещё раз."
                    else
                        remember()
                        if tool == "L" then drawLine(cells, anchor.x, anchor.y, cursorX, cursorY)
                        elseif tool == "R" then drawRectangle(cells, anchor.x, anchor.y, cursorX, cursorY, false)
                        elseif tool == "F" then drawRectangle(cells, anchor.x, anchor.y, cursorX, cursorY, true)
                        elseif tool == "C" then drawCircle(cells, anchor.x, anchor.y, cursorX, cursorY) end
                        tool, anchor, dirty = nil, nil, true
                        status = "Фигура добавлена."
                    end
                else
                    remember()
                    setPixel(cells, cursorX, cursorY)
                    dirty, status = true, "Точка поставлена."
                end
            elseif value == keys.escape then tool, anchor = nil, nil; status = "Действие отменено."
            end
        elseif event == "char" then
            local ch = value:lower()
            if ch == "p" then
                remember(); setPixel(cells, cursorX, cursorY); dirty = true; status = "Точка поставлена."
            elseif ch == "e" then
                remember(); setPixel(cells, cursorX, cursorY, BLANK); dirty = true; status = "Ячейка стёрта."
            elseif ch == "l" or ch == "r" or ch == "f" or ch == "c" then
                tool = ch:upper(); anchor = nil
                status = "Выбери первую точку: Enter."
            elseif ch == "x" then
                remember(); cells = blankCells(d.width, d.height); dirty = true; tool, anchor = nil, nil; status = "Поле очищено."
            elseif ch == "z" then
                if #undo > 0 then cells = table.remove(undo); dirty = true; status = "Последнее действие отменено."
                else status = "История отмены пуста." end
            elseif ch == "s" then
                saveCurrent()
            elseif ch == "q" then
                if dirty then
                    term.setCursorPos(1, sh)
                    term.write("Есть несохранённые изменения. Сохранить? (y/n/c): ")
                    local answer = read():lower()
                    if answer == "y" then
                        if saveCurrent() then return end
                    elseif answer == "n" then
                        return
                    end
                else
                    return
                end
            end
        end
    end
end

local function viewDrawing(d)
    local cells = stringsToCells(d.rows, d.width, d.height)
    local sw, sh = term.getSize()
    clearScreen()
    print(d.name .. "  [" .. d.width .. "x" .. d.height .. "]")
    local maxRows = math.min(d.height, sh - 4)
    local maxCols = math.min(d.width, sw - 2)
    for y = 1, maxRows do
        term.setCursorPos(2, y + 1)
        local row = {}
        for x = 1, maxCols do row[x] = cells[y][x] end
        term.write(table.concat(row))
    end
    pause("Просмотр завершён. Нажми любую клавишу...")
end

-- -----------------------------------------------------------------------------
-- Cryptography: PBKDF2-HMAC-SHA256 + ChaCha20 + HMAC-SHA256.
-- Note: CC:Tweaked's math.random is not a cryptographic RNG. This is suitable
-- for casual/private in-game exchange, not for highly sensitive information.
-- -----------------------------------------------------------------------------

local bit = bit32
local MOD32 = 4294967296

local function add32(...)
    local total = 0
    for i = 1, select("#", ...) do total = total + select(i, ...) end
    return total % MOD32
end

local function u32be(n)
    local a = math.floor(n / 16777216) % 256
    local b = math.floor(n / 65536) % 256
    local c = math.floor(n / 256) % 256
    local d = n % 256
    return string.char(a, b, c, d)
end

local function u32le(n)
    local a = n % 256
    local b = math.floor(n / 256) % 256
    local c = math.floor(n / 65536) % 256
    local d = math.floor(n / 16777216) % 256
    return string.char(a, b, c, d)
end

local function readU32BE(s, i)
    local a, b, c, d = s:byte(i, i + 3)
    return ((a * 256 + b) * 256 + c) * 256 + d
end

local function readU32LE(s, i)
    local a, b, c, d = s:byte(i, i + 3)
    return ((d * 256 + c) * 256 + b) * 256 + a
end

local SHA_K = {
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
    0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
    0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
    0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
    0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
    0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
}

local function sha256(message)
    local length = #message
    local bitLength = length * 8
    local high = math.floor(bitLength / MOD32)
    local low = bitLength % MOD32
    message = message .. string.char(128)
    local padding = (56 - (#message % 64)) % 64
    message = message .. string.rep("\0", padding) .. u32be(high) .. u32be(low)

    local h = {
        0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
        0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19,
    }

    for offset = 1, #message, 64 do
        local w = {}
        for i = 1, 16 do w[i] = readU32BE(message, offset + (i - 1) * 4) end
        for i = 17, 64 do
            local x, y = w[i - 15], w[i - 2]
            local s0 = bit.bxor(bit.rrotate(x, 7), bit.rrotate(x, 18), bit.rshift(x, 3))
            local s1 = bit.bxor(bit.rrotate(y, 17), bit.rrotate(y, 19), bit.rshift(y, 10))
            w[i] = add32(w[i - 16], s0, w[i - 7], s1)
        end

        local a, b, c, d = h[1], h[2], h[3], h[4]
        local e, f, g, hh = h[5], h[6], h[7], h[8]
        for i = 1, 64 do
            local s1 = bit.bxor(bit.rrotate(e, 6), bit.rrotate(e, 11), bit.rrotate(e, 25))
            local choose = bit.bxor(bit.band(e, f), bit.band(bit.bnot(e), g))
            local t1 = add32(hh, s1, choose, SHA_K[i], w[i])
            local s0 = bit.bxor(bit.rrotate(a, 2), bit.rrotate(a, 13), bit.rrotate(a, 22))
            local majority = bit.bxor(bit.band(a, b), bit.band(a, c), bit.band(b, c))
            local t2 = add32(s0, majority)
            hh, g, f, e = g, f, e, add32(d, t1)
            d, c, b, a = c, b, a, add32(t1, t2)
        end
        h[1] = add32(h[1], a); h[2] = add32(h[2], b)
        h[3] = add32(h[3], c); h[4] = add32(h[4], d)
        h[5] = add32(h[5], e); h[6] = add32(h[6], f)
        h[7] = add32(h[7], g); h[8] = add32(h[8], hh)
    end

    local out = {}
    for i = 1, 8 do out[i] = u32be(h[i]) end
    return table.concat(out)
end

local function hmacSha256(key, message)
    if #key > 64 then key = sha256(key) end
    key = key .. string.rep("\0", 64 - #key)
    local inner, outer = {}, {}
    for i = 1, 64 do
        local byte = key:byte(i)
        inner[i] = string.char(bit.bxor(byte, 0x36))
        outer[i] = string.char(bit.bxor(byte, 0x5c))
    end
    return sha256(table.concat(outer) .. sha256(table.concat(inner) .. message))
end

local function xorStrings(a, b)
    local out = {}
    for i = 1, math.min(#a, #b) do out[i] = string.char(bit.bxor(a:byte(i), b:byte(i))) end
    return table.concat(out)
end

local function pbkdf2(password, salt, iterations)
    local output = {}
    for blockIndex = 1, 2 do
        local u = hmacSha256(password, salt .. u32be(blockIndex))
        local t = u
        for _ = 2, iterations do
            u = hmacSha256(password, u)
            t = xorStrings(t, u)
        end
        output[#output + 1] = t
    end
    return table.concat(output) -- 64 bytes: encryption key + authentication key
end

local function quarterRound(x, ai, bi, ci, di)
    x[ai] = add32(x[ai], x[bi]); x[di] = bit.lrotate(bit.bxor(x[di], x[ai]), 16)
    x[ci] = add32(x[ci], x[di]); x[bi] = bit.lrotate(bit.bxor(x[bi], x[ci]), 12)
    x[ai] = add32(x[ai], x[bi]); x[di] = bit.lrotate(bit.bxor(x[di], x[ai]), 8)
    x[ci] = add32(x[ci], x[di]); x[bi] = bit.lrotate(bit.bxor(x[bi], x[ci]), 7)
end

local function chachaBlock(key, nonce, counter)
    local constants = "expand 32-byte k"
    local initial = {
        readU32LE(constants, 1), readU32LE(constants, 5), readU32LE(constants, 9), readU32LE(constants, 13),
    }
    for i = 1, 8 do initial[4 + i] = readU32LE(key, (i - 1) * 4 + 1) end
    initial[13] = counter
    initial[14] = readU32LE(nonce, 1)
    initial[15] = readU32LE(nonce, 5)
    initial[16] = readU32LE(nonce, 9)

    local x = {}
    for i = 1, 16 do x[i] = initial[i] end
    for _ = 1, 10 do
        quarterRound(x, 1, 5, 9, 13)
        quarterRound(x, 2, 6, 10, 14)
        quarterRound(x, 3, 7, 11, 15)
        quarterRound(x, 4, 8, 12, 16)
        quarterRound(x, 1, 6, 11, 16)
        quarterRound(x, 2, 7, 12, 13)
        quarterRound(x, 3, 8, 9, 14)
        quarterRound(x, 4, 5, 10, 15)
    end

    local output = {}
    for i = 1, 16 do output[i] = u32le(add32(x[i], initial[i])) end
    return table.concat(output)
end

local function chacha20(key, nonce, data)
    local output = {}
    local counter = 0
    for offset = 1, #data, 64 do
        if counter >= MOD32 then error("ChaCha20 counter overflow") end
        local block = chachaBlock(key, nonce, counter)
        local count = math.min(64, #data - offset + 1)
        local chunk = {}
        for i = 1, count do
            chunk[i] = string.char(bit.bxor(data:byte(offset + i - 1), block:byte(i)))
        end
        output[#output + 1] = table.concat(chunk)
        counter = counter + 1
    end
    return table.concat(output)
end

local function randomBytes(count)
    local bytes = {}
    for i = 1, count do bytes[i] = string.char(math.random(0, 255)) end
    return table.concat(bytes)
end

local function constantTimeEqual(a, b)
    if type(a) ~= "string" or type(b) ~= "string" or #a ~= #b then return false end
    local diff = 0
    for i = 1, #a do diff = bit.bor(diff, bit.bxor(a:byte(i), b:byte(i))) end
    return diff == 0
end

local function encryptPayload(plain, password)
    local salt = randomBytes(16)
    local nonce = randomBytes(12)
    local keys = pbkdf2(password, salt, 2048)
    local encKey, macKey = keys:sub(1, 32), keys:sub(33, 64)
    local cipher = chacha20(encKey, nonce, plain)
    local tag = hmacSha256(macKey, "CAD1" .. salt .. nonce .. cipher)
    return { kind = "CAD1", salt = salt, nonce = nonce, cipher = cipher, tag = tag }
end

local function decryptPayload(packet, password)
    if type(packet) ~= "table" or packet.kind ~= "CAD1" then return nil, "Неизвестный формат пакета." end
    if type(packet.salt) ~= "string" or #packet.salt ~= 16 then return nil, "Некорректная соль." end
    if type(packet.nonce) ~= "string" or #packet.nonce ~= 12 then return nil, "Некорректный nonce." end
    if type(packet.cipher) ~= "string" or #packet.cipher > 100000 then return nil, "Некорректный размер данных." end
    if type(packet.tag) ~= "string" or #packet.tag ~= 32 then return nil, "Некорректная подпись." end

    local keys = pbkdf2(password, packet.salt, 2048)
    local encKey, macKey = keys:sub(1, 32), keys:sub(33, 64)
    local expected = hmacSha256(macKey, "CAD1" .. packet.salt .. packet.nonce .. packet.cipher)
    if not constantTimeEqual(expected, packet.tag) then return nil, "Неверный пароль или пакет изменён." end
    return chacha20(encKey, packet.nonce, packet.cipher)
end

-- -----------------------------------------------------------------------------
-- Rednet transfer
-- -----------------------------------------------------------------------------

local function openNetwork()
    if rednet.isOpen() then return true end
    for _, name in ipairs(peripheral.getNames()) do
        if peripheral.getType(name) == "modem" then
            local ok = pcall(rednet.open, name)
            if ok and rednet.isOpen() then return true end
        end
    end
    return false
end

local function sendDrawing()
    clearScreen()
    if not openNetwork() then
        print("Модем не найден. Подключи модем к компьютеру.")
        pause()
        return
    end

    local selected = chooseDrawing()
    if not selected then return end
    local drawing, err = loadDrawing(selected.path)
    if not drawing then print(err); pause(); return end

    local target = tonumber(ask("ID компьютера-получателя: "))
    if not target or target < 0 or target ~= math.floor(target) then
        print("Некорректный ID.")
        pause()
        return
    end

    print("Пароль должен совпадать на обоих компьютерах.")
    local password = ask("Пароль (минимум 8 символов): ", true)
    if #password < 8 then print("Слишком короткий пароль."); pause(); return end

    local plain = textutils.serialize(drawing)
    local packet = encryptPayload(plain, password)
    local ok, sent = pcall(rednet.send, target, packet, PROTOCOL)
    if ok and sent then print("Пакет отправлен компьютеру " .. target .. ".")
    else print("Не удалось отправить пакет.") end
    pause()
end

local function receiveDrawing()
    clearScreen()
    if not openNetwork() then
        print("Модем не найден. Подключи модем к компьютеру.")
        pause()
        return
    end

    print("Ожидание чертежа по Rednet (60 секунд)...")
    print("ID этого компьютера: " .. os.getComputerID())
    local sender, packet = rednet.receive(PROTOCOL, 60)
    if not sender then print("Время ожидания истекло."); pause(); return end
    print("Пакет получен от компьютера " .. sender .. ".")
    local password = ask("Пароль отправителя: ", true)
    local plain, err = decryptPayload(packet, password)
    if not plain then print(err); pause(); return end

    local ok, drawing = pcall(textutils.unserialize, plain)
    if not ok or not validateDrawing(drawing) then
        print("Расшифрованные данные не являются корректным чертежом.")
        pause()
        return
    end

    local path = drawingPath(drawing.name)
    if fs.exists(path) then
        print("Чертёж с таким обозначением уже существует.")
        if ask("Перезаписать? (y/n): "):lower() ~= "y" then print("Импорт отменён."); pause(); return end
    end
    local saved, saveErr = saveDrawing(drawing)
    if saved then print("Импортирован: " .. drawing.name)
    else print(saveErr or "Ошибка сохранения.") end
    pause()
end

-- -----------------------------------------------------------------------------
-- Main menu
-- -----------------------------------------------------------------------------

local function createNewDrawing()
    clearScreen()
    print("НОВЫЙ ЧЕРТЁЖ")
    print("Формат: ГОСТ 01 02 03 В")
    print("Три пары цифр и один индекс: Ю / С / В / З")
    local name = ask("Обозначение: ")
    if not validName(name) then
        print("Неверный формат обозначения.")
        pause()
        return
    end

    local width, height = term.getSize()
    width = math.max(8, math.min(MAX_WIDTH, width - 3))
    height = math.max(5, math.min(MAX_HEIGHT, height - 6))
    local path = drawingPath(name)
    if fs.exists(path) then
        if ask("Такой чертёж уже существует. Перезаписать? (y/n): "):lower() ~= "y" then return end
    end
    editDrawing(makeDrawing(name, width, height))
end

local function openExistingDrawing()
    clearScreen()
    local selected = chooseDrawing()
    if not selected then return end
    local d, err = loadDrawing(selected.path)
    if not d then print(err); pause(); return end

    clearScreen()
    print(d.name)
    print("E — редактировать")
    print("V — только просмотр")
    print("Q — назад")
    local choice = ask("> "):lower()
    if choice == "e" then editDrawing(d)
    elseif choice == "v" then viewDrawing(d) end
end

local function main()
    math.randomseed(math.floor(((os.epoch and os.epoch("utc") or os.clock() * 1000) + os.getComputerID() * 7919) % 2147483647))
    fs.makeDir(DATA_DIR)

    while true do
        clearScreen()
        print("========================================")
        print("             " .. APP_NAME)
        print("========================================")
        print("Компьютер ID: " .. os.getComputerID())
        print("")
        print("1) Создать чертёж")
        print("2) Открыть / просмотреть чертёж")
        print("3) Отправить чертёж")
        print("4) Принять чертёж")
        print("5) Выход")
        print("")
        local choice = ask("Выбор: ")
        if choice == "1" then createNewDrawing()
        elseif choice == "2" then openExistingDrawing()
        elseif choice == "3" then sendDrawing()
        elseif choice == "4" then receiveDrawing()
        elseif choice == "5" then clearScreen(); return
        end
    end
end

local ok, err = pcall(main)
if not ok then
    clearScreen()
    print("Критическая ошибка:")
    print(tostring(err))
    print("Перезапусти программу командой: blueprint_cad")
end
