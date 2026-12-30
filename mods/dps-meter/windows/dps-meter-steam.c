/* Goobies 2 / UE4SS v4.0.0 x64. Lua loads this module on the game thread.
 * Use only the already-loaded clients. The game owns Steam's lifetime,
 * callbacks, and connections. Never accept unknown peers or poll their channels.
 */
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <bcrypt.h>
#include <stdint.h>
#include <stddef.h>
#include <stdbool.h>
#include <string.h>

#define EXPORT __declspec(dllexport)
#define CHANNEL 0x4c444d /* Limakuu DPS Meter */
#define FRAME_MAGIC INT64_C(0x4c494d4144505301)
#define APP_ID 3565090
#define STEAM_OK 1
#define NO_NAGLE 1
#define RELIABLE 8
#define AUTO_RESTART 32

/* Only the prefix of a SteamNetworkingMessage_t is read. The identity is
 * populated and decoded by Steam, never by casting player-provided bytes. */
typedef struct { uint64_t opaque[17]; } Identity;
typedef struct {
    const void *data;
    int32_t size;
    uint32_t connection;
    Identity sender;
} Message;

enum { KIND, PHASE, COUNT, TOKEN, ACK, THIRD, SEQUENCE, ECHO, DAMAGE, KILLS, DPS, MAX_DPS, FIELDS };
enum { HELLO = 1, SAMPLE = 2, LEAVE = 3 };
typedef struct { int64_t magic, fields[FIELDS]; } Frame;
typedef char require_x64[sizeof(void *) == 8 && offsetof(Message, sender) == 16 && sizeof(Frame) == 104 ? 1 : -1];

/* UE4SS embeds Lua and exports its C++ LuaMadeSimple API, not lua5x.dll.
 * The pinned loader constructs and destroys its own non-owning wrapper here.
 * The v4.0.0 release wrapper fits in 192 bytes on x64. No fields are accessed. */
typedef union { uint64_t alignment; unsigned char storage[512]; } Stack;
typedef struct {
    Stack *(*open)(Stack *, void *);
    void (*destroy)(Stack *);
    int (*size)(const Stack *);
    bool (*integer)(const Stack *, int);
    int64_t (*pop)(const Stack *, int);
    void (*push)(const Stack *, int64_t);
    const uint16_t *(*param_size)(void *);
    const uint16_t *(*return_offset)(void *);
    const uint8_t *(*param_count)(void *);
    void (*event)(void *, void *, void *);
} Engine;

typedef struct {
    void *(*messages)(void);
    void *(*user)(void);
    void *(*utils)(void);
    uint32_t (*app)(void *);
    uint64_t (*local_id)(void *);
    bool (*online)(void *);
    void *(*matchmaking)(void);
    int (*member_count)(void *, uint64_t);
    uint64_t (*member)(void *, uint64_t, int);
    uint64_t (*owner)(void *, uint64_t);
    void (*set_id)(Identity *, uint64_t);
    uint64_t (*get_id)(const Identity *);
    int (*send)(void *, const Identity *, const void *, uint32_t, int, int);
    int (*receive)(void *, int, Message **, int);
    void (*release)(Message *);
    bool (*close_channel)(void *, const Identity *, int);
} Steam;

static Engine engine;
static Steam steam;

/* The C++ ABI is specific to the supported UE4SS build. Refuse other
 * builds before constructing any wrapper, even if symbol names coincide. */
static bool supported_loader(HMODULE module)
{
    static const unsigned char expected[] = {
        0x38,0x43,0xd8,0x1a,0x82,0x80,0x09,0x6b,0x0d,0xe3,0xc7,0x50,0xee,0xbf,0x15,0x50,
        0x7e,0x37,0x4c,0x25,0x0d,0xc5,0x51,0xcb,0xf0,0x7e,0x7b,0xe7,0xac,0xc1,0xe2,0xba
    };
    wchar_t path[1024];
    DWORD length = GetModuleFileNameW(module, path, 1024);
    if (!length || length >= 1024) return false;
    HANDLE file = CreateFileW(path, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_DELETE,
                              NULL, OPEN_EXISTING, FILE_FLAG_SEQUENTIAL_SCAN, NULL);
    if (file == INVALID_HANDLE_VALUE) return false;
    BCRYPT_ALG_HANDLE algorithm = NULL;
    BCRYPT_HASH_HANDLE hash = NULL;
    unsigned char buffer[16384], digest[32];
    DWORD got;
    bool ok = false;
    if (BCryptOpenAlgorithmProvider(&algorithm, BCRYPT_SHA256_ALGORITHM, NULL, 0) < 0 ||
        BCryptCreateHash(algorithm, &hash, NULL, 0, NULL, 0, 0) < 0) goto done;
    while (ReadFile(file, buffer, sizeof buffer, &got, NULL)) {
        if (!got) {
            ok = BCryptFinishHash(hash, digest, sizeof digest, 0) >= 0 &&
                 memcmp(digest, expected, sizeof expected) == 0;
            break;
        }
        if (BCryptHashData(hash, buffer, got, 0) < 0) break;
    }
done:
    if (hash) BCryptDestroyHash(hash);
    if (algorithm) BCryptCloseAlgorithmProvider(algorithm, 0);
    CloseHandle(file);
    return ok;
}

#define BIND(module, member, name) do { \
    FARPROC symbol = GetProcAddress(module, name); \
    if (!symbol) return false; \
    memcpy(&(member), &symbol, sizeof symbol); \
} while (0)

static bool bind_engine(void)
{
    static int state;
    if (state) return state > 0;
    HMODULE ue = GetModuleHandleW(L"UE4SS.dll");
    state = -1;
    if (!ue || !supported_loader(ue)) return false;
    BIND(ue, engine.open, "??0Lua@LuaMadeSimple@RC@@QEAA@PEAUlua_State@@@Z");
    BIND(ue, engine.destroy, "??1Lua@LuaMadeSimple@RC@@QEAA@XZ");
    BIND(ue, engine.size, "?get_stack_size@Lua@LuaMadeSimple@RC@@QEBAHXZ");
    BIND(ue, engine.integer, "?is_integer@Lua@LuaMadeSimple@RC@@QEBA_NH@Z");
    BIND(ue, engine.pop, "?get_integer@Lua@LuaMadeSimple@RC@@QEBA_JH@Z");
    BIND(ue, engine.push, "?set_integer@Lua@LuaMadeSimple@RC@@QEBAX_J@Z");
    BIND(ue, engine.param_count, "?GetNumParms@UFunction@Unreal@RC@@QEBAAEBEXZ");
    BIND(ue, engine.param_size, "?GetParmsSize@UFunction@Unreal@RC@@QEBAAEBGXZ");
    BIND(ue, engine.return_offset, "?GetReturnValueOffset@UFunction@Unreal@RC@@QEBAAEBGXZ");
    BIND(ue, engine.event, "?ProcessEvent@UObject@Unreal@RC@@QEAAXPEAVUFunction@23@PEAX@Z");
    state = 1;
    return true;
}

static bool bind_steam(void)
{
    static bool ready;
    if (ready) return true;
    HMODULE api = GetModuleHandleW(L"steam_api64.dll");
    if (!api) return false;
    BIND(api, steam.messages, "SteamAPI_SteamNetworkingMessages_SteamAPI_v002");
    BIND(api, steam.user, "SteamAPI_SteamUser_v023");
    BIND(api, steam.utils, "SteamAPI_SteamUtils_v010");
    BIND(api, steam.app, "SteamAPI_ISteamUtils_GetAppID");
    BIND(api, steam.local_id, "SteamAPI_ISteamUser_GetSteamID");
    BIND(api, steam.online, "SteamAPI_ISteamUser_BLoggedOn");
    BIND(api, steam.matchmaking, "SteamAPI_SteamMatchmaking_v009");
    BIND(api, steam.member_count, "SteamAPI_ISteamMatchmaking_GetNumLobbyMembers");
    BIND(api, steam.member, "SteamAPI_ISteamMatchmaking_GetLobbyMemberByIndex");
    BIND(api, steam.owner, "SteamAPI_ISteamMatchmaking_GetLobbyOwner");
    BIND(api, steam.set_id, "SteamAPI_SteamNetworkingIdentity_SetSteamID64");
    BIND(api, steam.get_id, "SteamAPI_SteamNetworkingIdentity_GetSteamID64");
    BIND(api, steam.send, "SteamAPI_ISteamNetworkingMessages_SendMessageToUser");
    BIND(api, steam.receive, "SteamAPI_ISteamNetworkingMessages_ReceiveMessagesOnChannel");
    BIND(api, steam.release, "SteamAPI_SteamNetworkingMessage_t_Release");
    BIND(api, steam.close_channel, "SteamAPI_ISteamNetworkingMessages_CloseChannelWithUser");
    ready = true;
    return true;
}

static bool account(uint64_t id)
{
    /* Public universe, individual Steam account, desktop instance. */
    return (id >> 32) == 0x01100001 && (uint32_t)id != 0;
}

static bool arguments(Stack *stack, int count, int64_t *out)
{
    if (engine.size(stack) != count) return false;
    for (int i = 0; i < count; i++) {
        if (!engine.integer(stack, 1)) return false;
        out[i] = engine.pop(stack, 1);
    }
    return true;
}

static int context(Stack *stack)
{
    uint64_t id = 0;
    if (bind_steam()) {
        void *utils = steam.utils(), *user = steam.user();
        if (utils && user && steam.app(utils) == APP_ID && steam.online(user) && steam.messages())
            id = steam.local_id(user);
    }
    engine.push(stack, account(id) ? (int64_t)id : 0);
    engine.push(stack, (int64_t)GetTickCount64());
    return 2;
}

static int nonce(Stack *stack)
{
    uint64_t value;
    if (BCryptGenRandom(NULL, (PUCHAR)&value, sizeof value, BCRYPT_USE_SYSTEM_PREFERRED_RNG) < 0) return 0;
    engine.push(stack, (int64_t)((value >> 1) | 1));
    return 1;
}

/* The game can create a Steam lobby before every PlayerState is replicated.
 * Read its existing membership. Never join a lobby or publish metadata. */
static int lobby(Stack *stack)
{
    int64_t id;
    if (!arguments(stack, 1, &id)) return 0;
    uint64_t room = (uint64_t)id;
    if ((room >> 52) != 0x018 || !(room & (UINT64_C(0x40000) << 32))) return 0;
    void *matchmaking = steam.matchmaking();
    if (!matchmaking) return 0;
    int count = steam.member_count(matchmaking, room);
    if (count != 2 && count != 3) return 0;
    uint64_t owner = steam.owner(matchmaking, room);
    if (!account(owner)) return 0;
    engine.push(stack, (int64_t)owner);
    for (int i = 0; i < count; i++) {
        uint64_t member = steam.member(matchmaking, room, i);
        if (!account(member)) return 0;
        engine.push(stack, (int64_t)member);
    }
    return count + 1;
}

static int player(Stack *stack)
{
    /* Lua supplies three local, validated objects for this synchronous call.
     * FSteamID has no reflected fields, so a Lua struct return loses the ID.
     * Check the GetSteamIdFromPlayerState signature before calling the UFunction. */
    int64_t args[3];
    if (!arguments(stack, 3, args) || !args[0] || !args[1] || !args[2]) return 0;
    void *function = (void *)(uintptr_t)args[1];
    struct { void *state; uint64_t id; } params = { (void *)(uintptr_t)args[2], 0 };
    if (*engine.param_count(function) != 2 || *engine.param_size(function) != sizeof params ||
        *engine.return_offset(function) != sizeof(void *)) return 0;
    engine.event((void *)(uintptr_t)args[0], function, &params);
    if (!account(params.id)) return 0;
    engine.push(stack, (int64_t)params.id);
    return 1;
}

static int send_frame(Stack *stack)
{
    int64_t args[1 + FIELDS];
    if (!arguments(stack, 1 + FIELDS, args) || !account((uint64_t)args[0])) return 0;
    Frame frame;
    frame.magic = FRAME_MAGIC;
    memcpy(frame.fields, args + 1, sizeof frame.fields);
    if (frame.fields[KIND] < HELLO || frame.fields[KIND] > LEAVE) return 0;
    if (frame.fields[KIND] != SAMPLE)
        for (int i = DAMAGE; i < FIELDS; i++) frame.fields[i] = -1;
    void *messages = steam.messages();
    if (!messages) return 0;
    Identity who = {0};
    steam.set_id(&who, (uint64_t)args[0]);
    /* Bidirectional hellos implicitly accept just these peers. Repeated
     * snapshots replace older values, so only an explicit leave needs ordering. */
    int flags = NO_NAGLE | AUTO_RESTART;
    if (frame.fields[KIND] == LEAVE) flags = RELIABLE | NO_NAGLE;
    int result = steam.send(messages, &who, &frame, sizeof frame, flags, CHANNEL);
    engine.push(stack, result == STEAM_OK ? 1 : 0);
    return 1;
}

static int receive_frame(Stack *stack)
{
    void *messages = steam.messages();
    Message *message = NULL;
    if (!messages || steam.receive(messages, CHANNEL, &message, 1) != 1 || !message) return 0;
    Frame frame = {0};
    uint64_t peer = steam.get_id(&message->sender);
    if (message->size == (int32_t)sizeof frame && message->data) memcpy(&frame, message->data, sizeof frame);
    steam.release(message);
    if (!account(peer) || frame.magic != FRAME_MAGIC) {
        engine.push(stack, 0); /* Consumed invalid input. Let the caller continue its bounded poll. */
        return 1;
    }
    engine.push(stack, (int64_t)peer);
    for (int i = 0; i < FIELDS; i++) engine.push(stack, frame.fields[i]);
    return 1 + FIELDS;
}

static int close_peer(Stack *stack)
{
    int64_t id;
    if (!arguments(stack, 1, &id) || !account((uint64_t)id)) return 0;
    void *messages = steam.messages();
    if (messages) {
        Identity who = {0};
        steam.set_id(&who, (uint64_t)id);
        steam.close_channel(messages, &who, CHANNEL);
    }
    return 0;
}

static int invoke(void *lua, int (*operation)(Stack *), bool needs_steam)
{
    if (!bind_engine() || (needs_steam && !bind_steam())) return 0;
    Stack stack;
    engine.open(&stack, lua);
    int count = operation(&stack);
    engine.destroy(&stack);
    return count;
}

EXPORT int meter_context(void *lua) { return invoke(lua, context, false); }
EXPORT int meter_nonce(void *lua) { return invoke(lua, nonce, false); }
EXPORT int meter_lobby(void *lua) { return invoke(lua, lobby, true); }
EXPORT int meter_player(void *lua) { return invoke(lua, player, false); }
EXPORT int meter_send(void *lua) { return invoke(lua, send_frame, true); }
EXPORT int meter_receive(void *lua) { return invoke(lua, receive_frame, true); }
EXPORT int meter_close(void *lua) { return invoke(lua, close_peer, true); }
