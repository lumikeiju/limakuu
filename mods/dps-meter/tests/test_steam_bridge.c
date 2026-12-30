/* Offline Windows x64 test. No game, Steam client, or UE4SS installation. */
#include "../windows/dps-meter-steam.c"
#include <assert.h>
#include <stdio.h>

#define PEER INT64_C(0x0110000100000001)
#define ROOM INT64_C(0x0184000000000001)

static Stack stack;
static int64_t values[32];
static int top, sent_flags, releases, closes, result = STEAM_OK;
static int messages;
static Frame frame;
static Message incoming;
static bool pending;
static uint8_t parameters = 2;
static uint16_t bytes = 16, offset = 8;

static int size(const Stack *s) { assert(s == &stack); return top; }
static bool integer(const Stack *s, int i) { return i > 0 && i <= size(s); }

static int64_t pop(const Stack *s, int i)
{
    assert(i == 1 && size(s) > 0);
    int64_t value = values[0];
    --top;
    memmove(values, values + 1, (size_t)top * sizeof values[0]);
    return value;
}

static void push(const Stack *s, int64_t value)
{
    assert(size(s) < 32);
    values[top++] = value;
}

static const uint8_t *param_count(void *f) { assert(f == &bytes); return &parameters; }
static const uint16_t *param_size(void *f) { assert(f == &bytes); return &bytes; }
static const uint16_t *return_offset(void *f) { assert(f == &bytes); return &offset; }

static void event(void *object, void *function, void *params)
{
    assert(object == &stack && function == &bytes);
    void *state;
    memcpy(&state, params, sizeof state);
    assert(state == &messages);
    int64_t id = PEER;
    memcpy((char *)params + offset, &id, sizeof id);
}

static void player_args(void)
{
    top = 0;
    push(&stack, (int64_t)(uintptr_t)&stack);
    push(&stack, (int64_t)(uintptr_t)&bytes);
    push(&stack, (int64_t)(uintptr_t)&messages);
}

static void *client(void) { return &messages; }
static int lobby_size = 3, listed;
static int member_count(void *api, uint64_t room)
{
    assert(api == &messages && room == ROOM);
    listed = 0;
    return lobby_size;
}

static uint64_t lobby_owner(void *api, uint64_t room)
{
    assert(api == &messages && room == ROOM);
    return PEER;
}

static uint64_t member(void *api, uint64_t room, int index)
{
    assert(api == &messages && room == ROOM && index == listed && index < lobby_size);
    listed++;
    return (uint64_t)(PEER + index);
}

static void set_id(Identity *who, uint64_t id) { who->opaque[0] = id; }
static uint64_t get_id(const Identity *who) { return who->opaque[0]; }

static int send_packet(void *api, const Identity *who, const void *data, uint32_t length, int flags, int channel)
{
    assert(api == &messages && get_id(who) == PEER && channel == CHANNEL);
    assert(length == sizeof frame);
    memcpy(&frame, data, length);
    assert(frame.magic == FRAME_MAGIC);
    sent_flags = flags;
    return result;
}

static int receive_packet(void *api, int channel, Message **out, int count)
{
    assert(api == &messages && channel == CHANNEL && count == 1);
    if (!pending) return 0;
    pending = false;
    *out = &incoming;
    return 1;
}

static void release_packet(Message *packet)
{
    assert(packet == &incoming);
    releases++;
}

static bool close_channel(void *api, const Identity *who, int channel)
{
    assert(api == &messages && get_id(who) == PEER && channel == CHANNEL);
    closes++;
    return true;
}

static void send_args(int kind)
{
    top = 0;
    push(&stack, PEER);
    for (int i = 0; i < FIELDS; i++) push(&stack, i == KIND ? kind : 10 + i);
}

static void reject_packet(void)
{
    int before = releases;
    pending = true;
    top = 0;
    assert(receive_frame(&stack) == 1 && pop(&stack, 1) == 0 && releases == before + 1);
}

int main(void)
{
    assert(!bind_engine() && meter_context(NULL) == 0);
    engine.size = size;
    engine.integer = integer;
    engine.pop = pop;
    engine.push = push;
    engine.param_count = param_count;
    engine.param_size = param_size;
    engine.return_offset = return_offset;
    engine.event = event;
    steam.messages = client;
    steam.matchmaking = client;
    steam.member_count = member_count;
    steam.owner = lobby_owner;
    steam.member = member;
    steam.get_id = get_id;
    steam.set_id = set_id;
    steam.send = send_packet;
    steam.receive = receive_packet;
    steam.release = release_packet;
    steam.close_channel = close_channel;

    assert(nonce(&stack) == 1 && pop(&stack, 1) > 0);
    assert(!account(0) && !account(0x0110000100000000ULL) && !account(0x0180000100000001ULL));
    player_args();
    assert(player(&stack) == 1 && pop(&stack, 1) == PEER);
    player_args();
    offset = 4;
    assert(player(&stack) == 0);
    offset = 8;
    player_args();
    bytes = 12;
    assert(player(&stack) == 0);
    bytes = 16;

    push(&stack, PEER);
    assert(lobby(&stack) == 0);
    push(&stack, ROOM);
    assert(lobby(&stack) == 4 && listed == 3 && pop(&stack, 1) == PEER);
    for (int i = 0; i < 3; i++) assert(pop(&stack, 1) == PEER + i);
    lobby_size = 4;
    push(&stack, ROOM);
    assert(lobby(&stack) == 0 && !listed);

    send_args(HELLO);
    assert(send_frame(&stack) == 1 && pop(&stack, 1) == 1);
    assert(sent_flags == (NO_NAGLE | AUTO_RESTART));
    for (int i = DAMAGE; i < FIELDS; i++) assert(frame.fields[i] == -1);
    send_args(LEAVE);
    assert(send_frame(&stack) == 1 && sent_flags == (NO_NAGLE | RELIABLE));
    for (int i = DAMAGE; i < FIELDS; i++) assert(frame.fields[i] == -1);
    send_args(SAMPLE);
    result = 3;
    assert(send_frame(&stack) == 1 && pop(&stack, 1) == 0);
    result = STEAM_OK;
    send_args(SAMPLE);
    assert(send_frame(&stack) == 1 && pop(&stack, 1) == 1);
    assert(sent_flags == (NO_NAGLE | AUTO_RESTART));
    assert(receive_frame(&stack) == 0 && releases == 0);
    incoming.data = &frame;
    incoming.size = sizeof frame;
    set_id(&incoming.sender, PEER);
    pending = true;
    assert(receive_frame(&stack) == FIELDS + 1 && pop(&stack, 1) == PEER && releases == 1);
    for (int i = 0; i < FIELDS; i++) assert(pop(&stack, 1) == (i == KIND ? SAMPLE : 10 + i));

    incoming.size--;
    reject_packet();
    incoming.size += 2;
    reject_packet();
    incoming.size = sizeof frame;
    incoming.data = NULL;
    reject_packet();
    incoming.data = &frame;
    frame.magic++;
    reject_packet();
    frame.magic = FRAME_MAGIC;
    set_id(&incoming.sender, 42);
    reject_packet();
    sent_flags = 0;
    send_args(99);
    assert(send_frame(&stack) == 0);
    send_args(SAMPLE);
    values[0] = 1;
    assert(send_frame(&stack) == 0);
    send_args(SAMPLE);
    top--;
    assert(send_frame(&stack) == 0 && sent_flags == 0);
    top = 0;
    push(&stack, -1);
    assert(close_peer(&stack) == 0 && closes == 0);
    push(&stack, PEER);
    assert(close_peer(&stack) == 0 && closes == 1);
    puts("Steam bridge identity, wire format, flags, and ownership tests passed");
    return 0;
}
