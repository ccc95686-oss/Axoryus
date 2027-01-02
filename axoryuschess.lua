-- AureusChess.lua
-- Toàn bộ game "Câu Lạc Bộ Cờ Vua" trong một file.
-- Dán vào ServerScriptService dưới dạng Script (không phải ModuleScript).
-- Tự chạy cả server và client dựa trên RunService:IsServer().
local RunService = game:GetService("RunService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

-- ============================================================
-- 0. CẤU HÌNH
-- ============================================================
local CONFIG = {
    gameName = "Câu Lạc Bộ Cờ Vua",
    engineUrl = "https://your-service.example.com/bestmove",
    engineTimeout = 4,
    defaultMovetime = 800,
    defaultDepth = 18,
    aiDepthFallback = 3,
}

-- ============================================================
-- 1. LUẬT CỜ
-- ============================================================
local WHITE, BLACK = "white", "black"
local ChessEngine = {}
ChessEngine.WHITE, ChessEngine.BLACK = WHITE, BLACK

local function inBounds(r, c) return r >= 1 and r <= 8 and c >= 1 and c <= 8 end

local function cloneBoard(b)
    local nb = {}
    for r = 1, 8 do
        nb[r] = {}
        for c = 1, 8 do
            if b[r][c] then nb[r][c] = { color = b[r][c].color, type = b[r][c].type } end
        end
    end
    return nb
end

local function newBoard()
    local b = {}
    for r = 1, 8 do b[r] = {} end
    local back = { "rook", "knight", "bishop", "queen", "king", "bishop", "knight", "rook" }
    for c = 1, 8 do
        b[1][c] = { color = BLACK, type = back[c] }
        b[2][c] = { color = BLACK, type = "pawn" }
        b[7][c] = { color = WHITE, type = "pawn" }
        b[8][c] = { color = WHITE, type = back[c] }
    end
    return b
end

function ChessEngine.newGame()
    return {
        board = newBoard(),
        turn = WHITE,
        castling = { wK = true, wQ = true, bK = true, bQ = true },
        epTarget = nil,
        halfmove = 0,
        fullmove = 1,
        history = {},
    }
end

local function pseudoMoves(state, color)
    local b = state.board
    local moves = {}
    local function add(fr, fc, tr, tc, extra)
        local m = { from = { fr, fc }, to = { tr, tc } }
        if extra then
            for k, v in pairs(extra) do m[k] = v end
        end
        moves[#moves + 1] = m
    end

    for r = 1, 8 do
        for c = 1, 8 do
            local p = b[r][c]
            if p and p.color == color then
                local t = p.type
                if t == "pawn" then
                    local dir = (color == WHITE) and -1 or 1
                    local startRow = (color == WHITE) and 7 or 2
                    local promoRow = (color == WHITE) and 1 or 8
                    if inBounds(r + dir, c) and not b[r + dir][c] then
                        if r + dir == promoRow then
                            for _, pr in ipairs({ "queen", "rook", "bishop", "knight" }) do
                                add(r, c, r + dir, c, { promo = pr })
                            end
                        else
                            add(r, c, r + dir, c)
                        end
                        if r == startRow and not b[r + 2 * dir][c] then
                            add(r, c, r + 2 * dir, c)
                        end
                    end
                    for _, dc in ipairs({ -1, 1 }) do
                        local nr, nc = r + dir, c + dc
                        if inBounds(nr, nc) then
                            local tp = b[nr][nc]
                            if tp and tp.color ~= color then
                                if nr == promoRow then
                                    for _, pr in ipairs({ "queen", "rook", "bishop", "knight" }) do
                                        add(r, c, nr, nc, { promo = pr })
                                    end
                                else
                                    add(r, c, nr, nc)
                                end
                            elseif state.epTarget and state.epTarget[1] == nr and state.epTarget[2] == nc then
                                add(r, c, nr, nc, { ep = true })
                            end
                        end
                    end
                elseif t == "knight" then
                    for _, d in ipairs({ { -2, -1 }, { -2, 1 }, { -1, -2 }, { -1, 2 }, { 1, -2 }, { 1, 2 }, { 2, -1 }, { 2, 1 } }) do
                        local nr, nc = r + d[1], c + d[2]
                        if inBounds(nr, nc) then
                            local tp = b[nr][nc]
                            if not tp or tp.color ~= color then add(r, c, nr, nc) end
                        end
                    end
                elseif t == "bishop" or t == "rook" or t == "queen" then
                    local dirs
                    if t == "bishop" then dirs = { { -1, -1 }, { -1, 1 }, { 1, -1 }, { 1, 1 } }
                    elseif t == "rook" then dirs = { { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } }
                    else dirs = { { -1, -1 }, { -1, 1 }, { 1, -1 }, { 1, 1 }, { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } } end
                    for _, d in ipairs(dirs) do
                        local nr, nc = r + d[1], c + d[2]
                        while inBounds(nr, nc) do
                            local tp = b[nr][nc]
                            if not tp then
                                add(r, c, nr, nc)
                            else
                                if tp.color ~= color then add(r, c, nr, nc) end
                                break
                            end
                            nr, nc = nr + d[1], nc + d[2]
                        end
                    end
                elseif t == "king" then
                    for dr = -1, 1 do
                        for dc = -1, 1 do
                            if not (dr == 0 and dc == 0) then
                                local nr, nc = r + dr, c + dc
                                if inBounds(nr, nc) then
                                    local tp = b[nr][nc]
                                    if not tp or tp.color ~= color then add(r, c, nr, nc) end
                                end
                            end
                        end
                    end
                    local backRow = (color == WHITE) and 8 or 1
                    if r == backRow and c == 5 then
                        local kSide = (color == WHITE) and state.castling.wK or state.castling.bK
                        local qSide = (color == WHITE) and state.castling.wQ or state.castling.bQ
                        if kSide and not b[backRow][6] and not b[backRow][7]
                            and b[backRow][8] and b[backRow][8].type == "rook" and b[backRow][8].color == color then
                            add(r, c, backRow, 7, { castling = "king" })
                        end
                        if qSide and not b[backRow][4] and not b[backRow][3] and not b[backRow][2]
                            and b[backRow][1] and b[backRow][1].type == "rook" and b[backRow][1].color == color then
                            add(r, c, backRow, 3, { castling = "queen" })
                        end
                    end
                end
            end
        end
    end
    return moves
end

local function findKing(b, color)
    for r = 1, 8 do
        for c = 1, 8 do
            local p = b[r][c]
            if p and p.type == "king" and p.color == color then return r, c end
        end
    end
    return nil
end

local function squareAttacked(b, r, c, byColor)
    local function at(tr, tc)
        if inBounds(tr, tc) then return b[tr][tc] end
        return nil
    end

    local dir = (byColor == WHITE) and 1 or -1
    for _, dc in ipairs({ -1, 1 }) do
        local p = at(r + dir, c + dc)
        if p and p.color == byColor and p.type == "pawn" then return true end
    end
    for _, d in ipairs({ { -2, -1 }, { -2, 1 }, { -1, -2 }, { -1, 2 }, { 1, -2 }, { 1, 2 }, { 2, -1 }, { 2, 1 } }) do
        local p = at(r + d[1], c + d[2])
        if p and p.color == byColor and p.type == "knight" then return true end
    end
    for dr = -1, 1 do
        for dc = -1, 1 do
            if not (dr == 0 and dc == 0) then
                local p = at(r + dr, c + dc)
                if p and p.color == byColor and p.type == "king" then return true end
            end
        end
    end
    for _, d in ipairs({ { -1, -1 }, { -1, 1 }, { 1, -1 }, { 1, 1 } }) do
        local nr, nc = r + d[1], c + d[2]
        while inBounds(nr, nc) do
            local p = b[nr][nc]
            if p then
                if p.color == byColor and (p.type == "bishop" or p.type == "queen") then return true end
                break
            end
            nr, nc = nr + d[1], nc + d[2]
        end
    end
    for _, d in ipairs({ { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } }) do
        local nr, nc = r + d[1], c + d[2]
        while inBounds(nr, nc) do
            local p = b[nr][nc]
            if p then
                if p.color == byColor and (p.type == "rook" or p.type == "queen") then return true end
                break
            end
            nr, nc = nr + d[1], nc + d[2]
        end
    end
    return false
end

function ChessEngine.inCheck(state, color)
    local kr, kc = findKing(state.board, color)
    if not kr then return false end
    return squareAttacked(state.board, kr, kc, (color == WHITE) and BLACK or WHITE)
end

local function applyMove(state, move)
    local b = cloneBoard(state.board)
    local p = b[move.from[1]][move.from[2]]
    local color = p.color
    local nc = {
        wK = state.castling.wK, wQ = state.castling.wQ,
        bK = state.castling.bK, bQ = state.castling.bQ,
    }
    local ep = nil
    local hm = state.halfmove + 1

    if move.ep then
        b[move.from[1]][move.to[2]] = nil
        hm = 0
    end
    b[move.to[1]][move.to[2]] = p
    b[move.from[1]][move.from[2]] = nil
    if move.promo then p.type = move.promo; hm = 0 end
    if p.type == "pawn" and math.abs(move.to[1] - move.from[1]) == 2 then
        ep = { (move.from[1] + move.to[1]) / 2, move.from[2] }
        hm = 0
    end
    if p.type == "king" then
        if color == WHITE then nc.wK = false; nc.wQ = false
        else nc.bK = false; nc.bQ = false end
        if move.castling == "king" then
            local br = move.to[1]
            b[br][6] = b[br][8]
            b[br][8] = nil
        elseif move.castling == "queen" then
            local br = move.to[1]
            b[br][4] = b[br][1]
            b[br][1] = nil
        end
    end
    if p.type == "rook" then
        if color == WHITE and move.from[1] == 8 and move.from[2] == 1 then nc.wQ = false end
        if color == WHITE and move.from[1] == 8 and move.from[2] == 8 then nc.wK = false end
        if color == BLACK and move.from[1] == 1 and move.from[2] == 1 then nc.bQ = false end
        if color == BLACK and move.from[1] == 1 and move.from[2] == 8 then nc.bK = false end
    end
    local cap = state.board[move.to[1]][move.to[2]]
    if cap and cap.type == "rook" then
        if cap.color == WHITE and move.to[1] == 8 and move.to[2] == 1 then nc.wQ = false end
        if cap.color == WHITE and move.to[1] == 8 and move.to[2] == 8 then nc.wK = false end
        if cap.color == BLACK and move.to[1] == 1 and move.to[2] == 1 then nc.bQ = false end
        if cap.color == BLACK and move.to[1] == 1 and move.to[2] == 8 then nc.bK = false end
    end
    return {
        board = b,
        turn = (color == WHITE) and BLACK or WHITE,
        castling = nc,
        epTarget = ep,
        halfmove = hm,
        fullmove = state.fullmove + ((color == BLACK) and 1 or 0),
        history = state.history,
    }
end

local function legalMoves(state, color)
    local out = {}
    for _, m in ipairs(pseudoMoves(state, color)) do
        if not ChessEngine.inCheck(applyMove(state, m), color) then
            out[#out + 1] = m
        end
    end
    return out
end

ChessEngine.legalMoves = legalMoves
ChessEngine.applyMove = applyMove

function ChessEngine.isLegal(state, from, to, promo)
    local p = state.board[from[1]][from[2]]
    if not p or p.color ~= state.turn then return false, "not your turn" end
    for _, m in ipairs(legalMoves(state, state.turn)) do
        if m.from[1] == from[1] and m.from[2] == from[2]
            and m.to[1] == to[1] and m.to[2] == to[2] then
            if promo then
                if m.promo == promo then return true, m end
            elseif not m.promo then
                return true, m
            elseif m.promo == "queen" then
                return true, m
            end
        end
    end
    return false, "illegal move"
end

function ChessEngine.play(state, from, to, promo)
    local ok, m = ChessEngine.isLegal(state, from, to, promo)
    if not ok then return nil, m end
    local ns = applyMove(state, m)
    local opp = ns.turn
    local status = "ongoing"
    if #legalMoves(ns, opp) == 0 then
        status = ChessEngine.inCheck(ns, opp) and "checkmate" or "stalemate"
    elseif ns.halfmove >= 100 then
        status = "draw"
    end
    return ns, nil, status, m
end

-- ============================================================
-- 2. FEN + UCI
-- ============================================================
local ChessFen = {}

local CHAR_BY_PIECE = {
    white = { king = "K", queen = "Q", rook = "R", bishop = "B", knight = "N", pawn = "P" },
    black = { king = "k", queen = "q", rook = "r", bishop = "b", knight = "n", pawn = "p" },
}

function ChessFen.fromState(state)
    local rows = {}
    for r = 1, 8 do
        local s, empty = {}, 0
        for c = 1, 8 do
            local p = state.board[r][c]
            if p then
                if empty > 0 then s[#s + 1] = tostring(empty); empty = 0 end
                s[#s + 1] = CHAR_BY_PIECE[p.color][p.type]
            else
                empty = empty + 1
            end
        end
        if empty > 0 then s[#s + 1] = tostring(empty) end
        rows[#rows + 1] = table.concat(s)
    end
    local cast = ""
    if state.castling.wK then cast = cast .. "K" end
    if state.castling.wQ then cast = cast .. "Q" end
    if state.castling.bK then cast = cast .. "k" end
    if state.castling.bQ then cast = cast .. "q" end
    if cast == "" then cast = "-" end
    local ep = "-"
    if state.epTarget then
        ep = string.char(96 + state.epTarget[2]) .. tostring(9 - state.epTarget[1])
    end
    local turnChar = (state.turn == "white") and "w" or "b"
    return table.concat(rows, "/") .. " " .. turnChar .. " " .. cast
        .. " " .. ep .. " " .. tostring(state.halfmove) .. " " .. tostring(state.fullmove)
end

function ChessFen.uciToMove(uci)
    local ff = uci:sub(1, 1):byte() - 96
    local fr = 9 - tonumber(uci:sub(2, 2))
    local tf = uci:sub(3, 3):byte() - 96
    local tr = 9 - tonumber(uci:sub(4, 4))
    local promo = nil
    local pchar = uci:sub(5, 5)
    if pchar ~= "" then
        local map = { q = "queen", r = "rook", b = "bishop", n = "knight" }
        promo = map[pchar:lower()]
    end
    return { from = { fr, ff }, to = { tr, tf }, promo = promo }
end

function ChessFen.moveToUci(move)
    local ff = string.char(96 + move.from[2])
    local fr = tostring(9 - move.from[1])
    local tf = string.char(96 + move.to[2])
    local tr = tostring(9 - move.to[1])
    local promo = ""
    if move.promo then
        local map = { queen = "q", rook = "r", bishop = "b", knight = "n" }
        promo = map[move.promo]
    end
    return ff .. fr .. tf .. tr .. promo
end

-- ============================================================
-- 3. AI + STOCKFISH
-- ============================================================
local ChessAI = {}
local PIECE_VALUE = { pawn = 100, knight = 320, bishop = 330, rook = 500, queen = 900, king = 20000 }

local function boardEval(state, perspective)
    local score = 0
    for r = 1, 8 do
        for c = 1, 8 do
            local p = state.board[r][c]
            if p then
                local v = PIECE_VALUE[p.type]
                if p.color == perspective then score = score + v else score = score - v end
            end
        end
    end
    return score
end

local function minimax(state, depth, alpha, beta, color)
    if depth == 0 then return boardEval(state, color), nil end
    local moves = ChessEngine.legalMoves(state, state.turn)
    if #moves == 0 then
        if ChessEngine.inCheck(state, state.turn) then
            return (state.turn == color) and -100000 or 100000, nil
        end
        return 0, nil
    end
    local bestMove = nil
    local bestScore = (state.turn == color) and -math.huge or math.huge
    for _, m in ipairs(moves) do
        local ns = ChessEngine.applyMove(state, m)
        local sc = minimax(ns, depth - 1, alpha, beta, color)
        if state.turn == color then
            if sc > bestScore then bestScore = sc; bestMove = m end
            if bestScore > alpha then alpha = bestScore end
        else
            if sc < bestScore then bestScore = sc; bestMove = m end
            if bestScore < beta then beta = bestScore end
        end
        if beta <= alpha then break end
    end
    return bestScore, bestMove
end

function ChessAI.localBestMove(state, depth)
    depth = depth or CONFIG.aiDepthFallback
    local _, m = minimax(state, depth, -math.huge, math.huge, state.turn)
    return m
end

function ChessAI.remoteBestMove(state)
    local fen = ChessFen.fromState(state)
    local body = HttpService:JSONEncode({
        fen = fen,
        movetime = CONFIG.defaultMovetime,
        depth = CONFIG.defaultDepth,
    })
    local ok, res = pcall(function()
        return HttpService:RequestAsync({
            Url = CONFIG.engineUrl,
            Method = "POST",
            Headers = { ["Content-Type"] = "application/json" },
            Body = body,
        })
    end)
    if not ok or not res or not res.Success then return nil end
    local decoded
    local okDecode = pcall(function()
        decoded = HttpService:JSONDecode(res.Body)
    end)
    if not okDecode or not decoded or not decoded.bestmove or decoded.bestmove == "(none)" then
        return nil
    end
    return ChessFen.uciToMove(decoded.bestmove)
end

function ChessAI.bestMove(state)
    local m = ChessAI.remoteBestMove(state)
    if m then
        local ok = ChessEngine.isLegal(state, m.from, m.to, m.promo)
        if ok then return m, "stockfish" end
    end
    return ChessAI.localBestMove(state, 3), "luau-fallback"
end

-- ============================================================
-- 4. ROOM MANAGER
-- ============================================================
local RoomManager = {}
local rooms = {}
local roomByPlayer = {}
local counter = 0

local function genCode()
    counter = counter + 1
    return string.format("CLB%04d", counter)
end

function RoomManager.createRoom(mode, hostPlayer)
    local code = genCode()
    rooms[code] = {
        code = code,
        mode = mode,
        white = hostPlayer,
        black = (mode == "hotseat") and hostPlayer or nil,
        state = nil,
        status = "ongoing",
        started = (mode == "hotseat" or mode == "ai"),
    }
    roomByPlayer[hostPlayer] = code
    return code, rooms[code]
end

function RoomManager.joinRoom(code, player)
    local r = rooms[code]
    if not r then return false, "phòng không tồn tại" end
    if r.mode == "ai" then return false, "phòng đấu máy không join được" end
    if r.black and r.black ~= player then return false, "phòng đã đủ" end
    r.black = player
    r.started = true
    roomByPlayer[player] = code
    return true, r
end

function RoomManager.leaveRoom(player)
    local code = roomByPlayer[player]
    if not code then return end
    local r = rooms[code]
    if r then
        if r.white == player then r.white = r.black end
        if r.black == player then r.black = nil end
        if r.white or r.black then r.started = false end
    end
    roomByPlayer[player] = nil
end

function RoomManager.getRoom(code)
    return rooms[code]
end

-- ============================================================
-- 5. SERVER LOGIC
-- ============================================================
local function startServer()
    local remotes = Instance.new("Folder")
    remotes.Name = "ChessRemotes"
    remotes.Parent = ReplicatedStorage

    local function makeRemote(name, cls)
        local r = Instance.new(cls)
        r.Name = name
        r.Parent = remotes
        return r
    end

    local CreateRoom = makeRemote("CreateRoom", "RemoteFunction")
    local JoinRoom = makeRemote("JoinRoom", "RemoteFunction")
    local MakeMove = makeRemote("MakeMove", "RemoteFunction")
    local RequestHint = makeRemote("RequestHint", "RemoteFunction")
    local StateUpdate = makeRemote("StateUpdate", "RemoteEvent")
    local GameOver = makeRemote("GameOver", "RemoteEvent")

    local function boardToTable(state)
        local out = {}
        for r = 1, 8 do
            out[r] = {}
            for c = 1, 8 do
                local p = state.board[r][c]
                if p then out[r][c] = { color = p.color, type = p.type } end
            end
        end
        return out
    end

    local function pushState(room)
        if not room.state then return end
        local payload = {
            code = room.code,
            board = boardToTable(room.state),
            turn = room.state.turn,
            status = room.status,
            mode = room.mode,
        }
        if room.white then StateUpdate:FireClient(room.white, payload) end
        if room.black and room.black ~= room.white then
            StateUpdate:FireClient(room.black, payload)
        end
    end

    local function finishIfDone(room, status)
        if status == "checkmate" or status == "stalemate" or status == "draw" then
            if room.white then GameOver:FireClient(room.white, status) end
            if room.black and room.black ~= room.white then
                GameOver:FireClient(room.black, status)
            end
        end
    end

    CreateRoom.OnServerInvoke = function(player, mode)
        if mode ~= "hotseat" and mode ~= "network" and mode ~= "ai" then
            return false, "mode không hợp lệ"
        end
        local code, room = RoomManager.createRoom(mode, player)
        room.state = ChessEngine.newGame()
        pushState(room)
        return true, code
    end

    JoinRoom.OnServerInvoke = function(player, code)
        local ok, room = RoomManager.joinRoom(code, player)
        if not ok then return false, room end
        pushState(room)
        return true, code
    end

    MakeMove.OnServerInvoke = function(player, code, from, to, promo)
        local room = RoomManager.getRoom(code)
        if not room or not room.state then return false, "phòng không tồn tại" end
        if room.status ~= "ongoing" then return false, "ván đã kết thúc" end

        local myColor
        if room.white == player then myColor = WHITE
        elseif room.black == player then myColor = BLACK end
        if not myColor then return false, "bạn không ở trong phòng này" end

        if room.mode == "ai" and myColor ~= WHITE then
            return false, "bạn là quân trắng trong chế độ đấu máy"
        end
        if room.state.turn ~= myColor then return false, "chưa đến lượt bạn" end

        local ns, err, status = ChessEngine.play(room.state, from, to, promo)
        if not ns then return false, err end
        room.state = ns
        room.status = status
        pushState(room)
        if status ~= "ongoing" then
            finishIfDone(room, status)
            return true, status
        end

        if room.mode == "ai" and room.state.turn == BLACK then
            local move = ChessAI.bestMove(room.state)
            if move then
                local ns2, _, st2 = ChessEngine.play(room.state, move.from, move.to, move.promo)
                if ns2 then
                    room.state = ns2
                    room.status = st2
                    pushState(room)
                    if st2 ~= "ongoing" then finishIfDone(room, st2) end
                end
            end
        end

        return true, status
    end

    RequestHint.OnServerInvoke = function(player, code)
        local room = RoomManager.getRoom(code)
        if not room or not room.state then return nil end
        local move, source = ChessAI.bestMove(room.state)
        if not move then return nil end
        return {
            from = move.from,
            to = move.to,
            promo = move.promo,
            uci = ChessFen.moveToUci(move),
            source = source,
        }
    end

    Players.PlayerRemoving:Connect(function(player)
        RoomManager.leaveRoom(player)
    end)
end

-- ============================================================
-- 6. CLIENT LOGIC
-- ============================================================
local function startClient()
    local player = Players.LocalPlayer
    local playerGui = player:WaitForChild("PlayerGui")

    local remotes = ReplicatedStorage:WaitForChild("ChessRemotes")
    local CreateRoom = remotes:WaitForChild("CreateRoom")
    local JoinRoom = remotes:WaitForChild("JoinRoom")
    local MakeMove = remotes:WaitForChild("MakeMove")
    local RequestHint = remotes:WaitForChild("RequestHint")
    local StateUpdate = remotes:WaitForChild("StateUpdate")
    local GameOver = remotes:WaitForChild("GameOver")

    local currentRoom = nil
    local currentState = nil
    local selectedSquare = nil
    local myColor = "white"
    local squareButtons = {}

    local screenGui = Instance.new("ScreenGui")
    screenGui.Name = "AureusChess"
    screenGui.ResetOnSpawn = false
    screenGui.Parent = playerGui

    local mainFrame = Instance.new("Frame")
    mainFrame.Size = UDim2.new(0, 620, 0, 700)
    mainFrame.Position = UDim2.new(0.5, -310, 0.5, -350)
    mainFrame.BackgroundColor3 = Color3.fromRGB(30, 30, 35)
    mainFrame.BorderSizePixel = 0
    mainFrame.Parent = screenGui

    local title = Instance.new("TextLabel")
    title.Size = UDim2.new(1, 0, 0, 40)
    title.BackgroundColor3 = Color3.fromRGB(45, 45, 55)
    title.TextColor3 = Color3.fromRGB(240, 220, 160)
    title.Font = Enum.Font.GothamBold
    title.TextSize = 20
    title.Text = "Câu Lạc Bộ Cờ Vua"
    title.Parent = mainFrame

    local boardFrame = Instance.new("Frame")
    boardFrame.Size = UDim2.new(0, 560, 0, 560)
    boardFrame.Position = UDim2.new(0.5, -280, 0, 50)
    boardFrame.BackgroundColor3 = Color3.fromRGB(60, 60, 70)
    boardFrame.Parent = mainFrame

    local statusLabel = Instance.new("TextLabel")
    statusLabel.Size = UDim2.new(1, -120, 0, 30)
    statusLabel.Position = UDim2.new(0, 10, 1, -45)
    statusLabel.BackgroundTransparency = 1
    statusLabel.TextColor3 = Color3.fromRGB(230, 230, 230)
    statusLabel.Font = Enum.Font.Gotham
    statusLabel.TextSize = 14
    statusLabel.Text = "Chọn chế độ chơi"
    statusLabel.TextXAlignment = Enum.TextXAlignment.Left
    statusLabel.Parent = mainFrame

    local hintButton = Instance.new("TextButton")
    hintButton.Size = UDim2.new(0, 100, 0, 30)
    hintButton.Position = UDim2.new(1, -110, 1, -45)
    hintButton.BackgroundColor3 = Color3.fromRGB(80, 120, 80)
    hintButton.TextColor3 = Color3.fromRGB(255, 255, 255)
    hintButton.Font = Enum.Font.GothamBold
    hintButton.TextSize = 14
    hintButton.Text = "Gợi ý"
    hintButton.Parent = mainFrame
    hintButton.Visible = false

    local menuFrame = Instance.new("Frame")
    menuFrame.Size = UDim2.new(0, 320, 0, 300)
    menuFrame.Position = UDim2.new(0.5, -160, 0.5, -150)
    menuFrame.BackgroundColor3 = Color3.fromRGB(40, 40, 50)
    menuFrame.BorderSizePixel = 0
    menuFrame.Parent = screenGui

    local menuTitle = Instance.new("TextLabel")
    menuTitle.Size = UDim2.new(1, 0, 0, 40)
    menuTitle.BackgroundTransparency = 1
    menuTitle.TextColor3 = Color3.fromRGB(240, 220, 160)
    menuTitle.Font = Enum.Font.GothamBold
    menuTitle.TextSize = 18
    menuTitle.Text = "Chọn chế độ"
    menuTitle.Parent = menuFrame

    local function makeMenuButton(text, y, callback)
        local b = Instance.new("TextButton")
        b.Size = UDim2.new(1, -40, 0, 40)
        b.Position = UDim2.new(0, 20, 0, y)
        b.BackgroundColor3 = Color3.fromRGB(70, 70, 90)
        b.TextColor3 = Color3.fromRGB(240, 240, 240)
        b.Font = Enum.Font.GothamBold
        b.TextSize = 15
        b.Text = text
        b.Parent = menuFrame
        b.Activated:Connect(callback)
        return b
    end

    makeMenuButton("Hotseat (2 người cùng máy)", 50, function()
        local ok, code = CreateRoom:InvokeServer("hotseat")
        if ok then
            currentRoom = code
            myColor = "white"
            menuFrame.Visible = false
            hintButton.Visible = true
        else
            statusLabel.Text = "Lỗi: " .. tostring(code)
        end
    end)

    makeMenuButton("Tạo phòng qua mạng", 100, function()
        local ok, code = CreateRoom:InvokeServer("network")
        if ok then
            currentRoom = code
            myColor = "white"
            statusLabel.Text = "Room code: " .. code .. " — chờ đối thủ..."
            menuFrame.Visible = false
            hintButton.Visible = true
        else
            statusLabel.Text = "Lỗi: " .. tostring(code)
        end
    end)

    makeMenuButton("Nhập room code để join", 150, function()
        local box = Instance.new("TextBox")
        box.Size = UDim2.new(1, -40, 0, 30)
        box.Position = UDim2.new(0, 20, 0, 200)
        box.BackgroundColor3 = Color3.fromRGB(60, 60, 70)
        box.TextColor3 = Color3.fromRGB(255, 255, 255)
        box.Font = Enum.Font.Gotham
        box.TextSize = 14
        box.Text = ""
        box.PlaceholderText = "CLB0001"
        box.Parent = menuFrame
        box.FocusLost:Connect(function()
            local ok, code = JoinRoom:InvokeServer(box.Text)
            if ok then
                currentRoom = code
                myColor = "black"
                menuFrame.Visible = false
                hintButton.Visible = true
            else
                statusLabel.Text = "Join thất bại: " .. tostring(code)
            end
        end)
    end)

    makeMenuButton("Đấu với máy", 250, function()
        local ok, code = CreateRoom:InvokeServer("ai")
        if ok then
            currentRoom = code
            myColor = "white"
            menuFrame.Visible = false
            hintButton.Visible = true
        else
            statusLabel.Text = "Lỗi: " .. tostring(code)
        end
    end)

    local PIECE_SYMBOL = {
        white = { king = "♔", queen = "♕", rook = "♖", bishop = "♗", knight = "♘", pawn = "♙" },
        black = { king = "♚", queen = "♛", rook = "♜", bishop = "♝", knight = "♞", pawn = "♟" },
    }

    local function resetHighlights()
        for r = 1, 8 do
            for c = 1, 8 do
                local btn = squareButtons[r][c]
                if btn then
                    btn.BackgroundColor3 = ((r + c) % 2 == 0) and Color3.fromRGB(240, 217, 181) or Color3.fromRGB(181, 136, 99)
                end
            end
        end
    end

    for r = 1, 8 do
        squareButtons[r] = {}
        for c = 1, 8 do
            local btn = Instance.new("TextButton")
            btn.Size = UDim2.new(0, 70, 0, 70)
            btn.Position = UDim2.new(0, (c - 1) * 70, 0, (r - 1) * 70)
            btn.BackgroundColor3 = ((r + c) % 2 == 0) and Color3.fromRGB(240, 217, 181) or Color3.fromRGB(181, 136, 99)
            btn.TextColor3 = Color3.fromRGB(0, 0, 0)
            btn.Font = Enum.Font.GothamBold
            btn.TextSize = 48
            btn.Text = ""
            btn.Parent = boardFrame
            btn.Activated:Connect(function()
                if not currentState or not currentRoom then return end
                if currentState.turn ~= myColor then return end
                local p = currentState.board[r][c]
                if selectedSquare then
                    local from = selectedSquare
                    selectedSquare = nil
                    resetHighlights()
                    local ok, status = MakeMove:InvokeServer(currentRoom, from, { r, c }, nil)
                    if not ok then
                        statusLabel.Text = "Nước đi không hợp lệ: " .. tostring(status)
                    end
                elseif p and p.color == myColor then
                    selectedSquare = { r, c }
                    btn.BackgroundColor3 = Color3.fromRGB(120, 200, 120)
                    statusLabel.Text = "Đã chọn (" .. r .. "," .. c .. ")"
                end
            end)
        end
    end

    local function renderBoard(payload)
        currentState = payload
        for r = 1, 8 do
            for c = 1, 8 do
                local p = payload.board[r][c]
                local btn = squareButtons[r][c]
                if p then
                    btn.Text = PIECE_SYMBOL[p.color][p.type]
                    btn.TextColor3 = (p.color == "white") and Color3.fromRGB(250, 250, 250) or Color3.fromRGB(20, 20, 20)
                else
                    btn.Text = ""
                end
            end
        end
        statusLabel.Text = "Lượt: " .. (payload.turn == "white" and "Trắng" or "Đen")
            .. " | Trạng thái: " .. (payload.status or "ongoing")
    end

    StateUpdate.OnClientEvent:Connect(function(payload)
        if payload.code == currentRoom or currentRoom == nil then
            if currentRoom == nil then currentRoom = payload.code end
            renderBoard(payload)
        end
    end)

    GameOver.OnClientEvent:Connect(function(status)
        statusLabel.Text = "Kết thúc: " .. status
    end)

    hintButton.Activated:Connect(function()
        if not currentRoom then return end
        local result = RequestHint:InvokeServer(currentRoom)
        if result then
            statusLabel.Text = "Gợi ý: " .. result.uci .. " (" .. result.source .. ")"
        else
            statusLabel.Text = "Không lấy được gợi ý"
        end
    end)
end

-- ============================================================
-- 7. ENTRY
-- ============================================================
if RunService:IsServer() then
    startServer()
else
    startClient()
end

return true
