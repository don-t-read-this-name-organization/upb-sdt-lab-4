// ============================================================
//  Setup
// ============================================================
#set document(
  title: "Shared Playlists and Synchronized Listening",
  author: "Roi Bachynskyi",
)
#set page(paper: "a4", margin: 2.5cm, numbering: "1")
#set text(font: "New Computer Modern", size: 11pt, lang: "en")
#set par(justify: true, leading: 0.65em)
#set heading(numbering: "1.1")
#show heading.where(level: 1): it => { pagebreak(weak: true); it; v(0.4em) }
#show link: it => underline(text(fill: rgb("#1a4f8b"), it))
#show raw.where(block: false): set text(size: 0.95em)
#show figure.caption: set text(size: 9.5pt)
#set table(inset: 6pt, stroke: 0.5pt + luma(160))
#show table.cell.where(y: 0): set text(weight: "bold")

#let diagram(path, caption, width: 100%) = figure(
  image(path, width: width),
  caption: caption,
)

// ============================================================
//  Title page
// ============================================================
#align(center + horizon)[
  #text(20pt, weight: "bold")[Shared Playlists and Synchronized Listening]
  #v(6pt)
  #text(13pt)[Architecture]
  #v(24pt)
]
#pagebreak()
#outline(indent: auto)

// ============================================================
= Architecture
// ============================================================

== Overview

The system is split by business capability. Each service owns its data and
its database, and no service reads another service's database. The browser
reaches the system through a single gateway, which handles ordinary requests
as well as the long-lived connections used for everything live. Audio does
not pass through the services: the Media service issues a short-lived signed
link, and the browser downloads the audio segments directly from file
storage.

The architecture names no products. It describes the responsibilities and
the kinds of storage and communication each part needs. @scalability shows
how each part can evolve as the number of users grows, and which kinds of
technology fit each stage.

#diagram("diagrams/architecture.svg",
  [Component view of the system]) <fig-arch>

== Services

#table(
  columns: (auto, 1fr, auto),
  table.header([Service], [Responsibility], [Data]),
  [Gateway], [Single entry point. Validates access tokens, applies rate
    limits, routes requests to services and holds the WebSocket connections
    of online users.], [connections, in memory],
  [Identity], [Registration, login, access and refresh tokens.],
    [own database],
  [User & Social], [Profiles, friendships and invitations to playlists and
    sessions.], [own database],
  [Playlist], [Shared playlists, collaborators and their roles, adding,
    removing and reordering songs.], [own database],
  [Catalog], [Song, album and artist metadata, and search.],
    [own database, search index],
  [Media], [Issues signed links to the audio files.], [file storage],
  [Listening Session], [Owns the playback state of every session and orders
    the host's commands.], [state in memory, snapshots in own database],
  [Chat], [Stores and distributes chat messages of a session.],
    [own database],
  [Notification], [Sends push and e-mail notifications in reaction to
    events.], [none],
)

Invitations live in the User & Social service because they depend on
friendships: only friends can be invited, and the friendship check is local
to that service.

The Listening Session service keeps the state of active sessions in memory,
because it is read and changed with every command and every participant who
joins. Each session has exactly one owner, the service instance that holds
it, and that owner applies the host's commands one at a time. A snapshot of
the state is written to the service's database after every change, so a
restarted instance can continue where it stopped.

== Communication

The services use three styles of communication, each for a different job.

1. *Request and response over HTTPS*, through the gateway, covers work such
   as creating a playlist, searching or accepting an invitation.

2. *WebSocket connections*, held by the gateway, carry everything that has
   to arrive immediately: playback commands, playback state, chat messages
   and playlist changes. The gateway forwards commands from a client to the
   Listening Session or Chat service and pushes their answers to every
   participant of the session.

3. *A message broker* carries durable domain events such as
   `InvitationCreated`, `PlaylistTrackAdded` or `ChatMessageSent`. A service
   publishes an event without knowing who consumes it. The Notification
   service, for example, sends a push message when an invitation is
   created, and the User & Social service does not know it exists. Events
   about one playlist carry the playlist's identifier, and the broker
   delivers events with the same identifier in the order they were
   published.

== Synchronization at a glance

The Listening Session service is the single source of truth for playback. It
stores the state of each session as:

```json
{
  trackId,
  positionMs,
  startedAt,
  isPlaying,
  version
}
```

and never updates the position while a song plays. The current position is
computed from the moment playback started:
`positionAt(t) = positionMs + (t - startedAt)` while playing.

When the host presses a button, the owner of the session checks that the
command comes from the host and is based on the latest `version`,
increments the version, and broadcasts the new state with an execution time
about _250 ms_ in the future. Each client knows the offset between its own
clock and the server's, so all of them apply the change at the same moment.
@seq-sync shows the full flow.12

// ============================================================
= Domain model
// ============================================================

== Modelling rules

Each service owns its classes. A class never holds an object that belongs to
another service; it holds only that object's identifier. A `PlaylistEntry`
stores a `trackId`, for example, and the Track itself stays in the Catalog
service. In the diagrams, solid lines are associations inside one service.
Dashed arrows marked `«ref by ID»` are references across services. Classes
that belong to another service appear in grey with the stereotype
`«external»` and without their members.

This rule keeps services independent. A service can change its internal
model, or its database, without breaking the others, as long as identifiers
and APIs stay the same.

#diagram("diagrams/class-overview.svg",
  [Overview of the domain classes, grouped by service]) <fig-class-overview>

== Identity service

#diagram("diagrams/class-identity.svg",
  [Classes of the Identity service], width: 70%) <fig-class-identity>

== User & Social service

#diagram("diagrams/class-social.svg",
  [Classes of the User & Social service]) <fig-class-social>

== Playlist service

#diagram("diagrams/class-playlist.svg",
  [Classes of the Playlist service]) <fig-class-playlist>

== Catalog service

#diagram("diagrams/class-catalog.svg",
  [Classes of the Catalog service], width: 70%) <fig-class-catalog>

== Media service

#diagram("diagrams/class-media.svg",
  [Classes of the Media service], width: 70%) <fig-class-media>

== Listening Session service

#diagram("diagrams/class-session.svg",
  [Classes of the Listening Session service]) <fig-class-session>

== Chat service

#diagram("diagrams/class-chat.svg",
  [Classes of the Chat service], width: 70%) <fig-class-chat>

// ============================================================
= Behaviour <behaviour>
// ============================================================
== Sequence diagrams

=== Inviting a friend to a playlist

#diagram("diagrams/seq-invite.svg",
  [Inviting a friend to a playlist (US1)]) <seq-invite>

=== Adding a song to a shared playlist

#diagram("diagrams/seq-add-song.svg",
  [Adding a song to a shared playlist (US2)]) <seq-add>

=== Chatting during a session

#diagram("diagrams/seq-chat.svg",
  [Chatting during a synced session (US3)]) <seq-chat>

=== Play, pause and skip

#diagram("diagrams/seq-playback-sync.svg",
  [Keeping play, pause and skip in sync (US4)]) <seq-sync>

=== Joining a session in progress

#diagram("diagrams/seq-join-session.svg",
  [Joining a session that is already playing]) <seq-join>

// ============================================================
= Security and privacy
// ============================================================

== Authentication

Users log in with e-mail and password through the Identity service, which
follows the OIDC standard. Passwords are stored only as Argon2id hashes. The
algorithm is deliberately slow and memory-hungry, so guessing passwords from
a leaked database is expensive.

After login the client receives two tokens. The access token is a JWT valid
for 15 minutes. It is signed by the Identity service, so every other service
can verify it with Identity's public key without calling Identity. The
refresh token is valid for 30 days and is used only to get a new access
token. It lives in an `HttpOnly` cookie that JavaScript cannot read, and the
database stores only its hash.

The WebSocket connection is authenticated with the same access token when it
opens. When the token expires, the client sends a fresh one over the open
connection; otherwise the server closes it.

== Authorization

The API Gateway only establishes who the user is. Whether the user may do
something is decided by the service that owns the data, because only that
service knows the rules. The user's identity always comes from the verified
token and never from the request body or URL, so a user cannot act as
someone else by changing an identifier in a request.

#table(
  columns: (1fr, 1fr, auto),
  table.header([Action], [Allowed for], [Checked by]),
  [Edit a playlist], [the owner and editors], [Playlist],
  [Invite to a playlist], [the owner and editors, and only friends can be
    invited], [Social, Playlist],
  [Invite to a session], [the host, and only friends can be invited],
    [Social, Session],
  [Join a session], [invited users], [Session],
  [Play, pause, skip, seek], [the host only], [Session],
  [Send and read chat], [session participants], [Chat],
  [Get an audio stream], [any logged-in user], [Media],
)

== Data in transit and at rest

All traffic between browsers and the system uses TLS, as HTTPS for requests
and WSS for WebSockets. The services run in a private network, and traffic
between them is encrypted as well.

Databases, file storage and backups are encrypted on disk. Database
passwords, signing keys and other secrets are kept in a secrets manager and
never in source code or container images.

Audio files are not public. A listener receives a signed link that is valid for a few minutes, and file storage serves a segment only if the signature is valid, so a shared link stops working shortly after it was issued.

== Common attacks

#table(
  columns: (auto, 1fr),
  table.header([Attack], [Protection]),
  [Script injection through chat (XSS)], [Messages are stored as plain text
    and displayed as text, never as HTML.],
  [SQL injection], [Only parameterized queries are used.],
  [Spam and flooding], [Rate limits on the gateway and on WebSocket
    messages, for example at most 5 chat messages per second.],
  [A listener trying to control playback], [The server checks that every
    command comes from the host. Hiding the buttons in the interface is only
    a convenience.],
)

// ============================================================
= Scalability <scalability>
// ============================================================

The architecture in @fig-arch is the first stage: one instance of each
service and a single gateway. It is simple to build and run, and it is
enough for a first group of users. This chapter describes how each part can
evolve as the number of users grows. Each stage solves the limits of the
previous one, and the move to the next stage should be driven by
measurements, such as connections per node, response times or database load,
rather than by a plan fixed in advance.

The business logic of the system is light. Two things grow fastest with the
number of users: the bandwidth needed to deliver audio, and the number of
long-lived WebSocket connections. Most of the changes below concentrate on
those two.

== Stage 1: one instance of each service

Every service runs once, the gateway handles both HTTPS requests and
WebSocket connections, and each session lives in the memory of the single
Listening Session instance. The limits of this stage are clear:

- Every component is a single point of failure.
- One gateway can hold only a limited number of open connections.
- One Listening Session instance holds every active session.
- All audio is served from file storage, wherever the listener is.

== Stage 2: several instances of each service

=== Stateless services

The Identity, User & Social, Playlist, Catalog, Media, Chat and Notification
services keep no state between requests, so several instances of each can
run behind a load balancer, and instances can be added and removed
automatically based on load. The same applies to the gateway for HTTPS
requests.

=== A separate connection service

The WebSocket part of the gateway moves into its own Connection Service.
The two kinds of traffic behave very differently. An HTTPS request lasts
milliseconds and any instance can answer it, while a WebSocket connection
lasts for a whole listening session and ties the client to one node.
Restarting a node of the HTTPS gateway goes unnoticed, but restarting a
connection node drops every connection on it, and all those clients
reconnect at once. Separated, each part scales by its own measure, requests
per second for one and open connections for the other, and the
connection nodes can be updated carefully, letting connections drain before
a node stops, without slowing down ordinary requests.

=== Partitioning sessions

The Listening Session service runs as several instances, and each session
still has exactly one owner. The owner is chosen from the session identifier
with consistent hashing, so every instance agrees on who owns which session
without asking anyone, and adding an instance moves only a small share of
the sessions. Connection nodes route each command to the owner of its
session, and the owner keeps processing the commands of a session one at a
time. The single order of commands, and with it the synchronization
guarantees, stays exactly as in stage 1.

The owner also remembers which connection node each participant is
connected to and sends every broadcast only to those nodes. If an owner
fails, another instance takes over its sessions by loading their latest
snapshots from the Session database. Clients keep playing from their last
known state during the takeover, which takes a few seconds.

=== Databases and the message broker

Each service database gets read replicas that answer reads, so the primary
handles only writes. The message broker splits each kind of event into
partitions by key, such as the playlist identifier. Events with the same key
stay in order, and consumers can be added up to the number of partitions.

#diagram("diagrams/scaling-stage2.svg",
  [Stage 2: several instances of each service]) <fig-stage2>

== Stage 3: specialised components

In stage 3 some general-purpose parts are replaced by components built for
one kind of load.

=== Shared in-memory state

The session owners eventually spend much of their effort on bookkeeping:
routing commands, failing over sessions and tracking which participant is on
which node. Moving the session state to a shared in-memory store removes
that work. The store offers an atomic compare-and-set: a new state is saved
only if the version has not changed since it was read. This operation takes
over the role of the sequencer, so any instance of the Listening Session
service can handle any session, and the failure of an instance goes
unnoticed. The order of commands stays single and total, because two
commands based on the same version can never both succeed.

The same store provides publish/subscribe. Every connection node subscribes
to the channels of the sessions its users take part in, and a broadcast is
published once instead of being sent to each node. The store is sharded by
session identifier, so all data and messages of one session stay on one
shard. The Chat service checks participants against the same store instead
of asking the Listening Session service for every message.

=== Caching and edge delivery

Popular playlists and catalogue data are cached in memory in front of the
databases. Audio segments, album covers and other static content are
delivered from edge servers close to the listeners, which keep copies of
popular content. File storage is reached only when an edge server does not
have a segment yet. Content is never changed in place: a new version gets a
new address, so cached copies never have to be invalidated.

=== Storage built for chat

Chat is almost only writes and reads of the latest messages of one session.
A distributed store optimised for writes fits this pattern well. Messages
are partitioned by session and time window, as described in the domain
model, every node accepts writes, and capacity grows with the number of
nodes. Each message is stored on three nodes, and an operation succeeds when
a majority of them confirm it.

One large chat platform followed this path. It started with all messages in
a single general-purpose database. When the data and its indexes no longer
fit in memory, response times became unpredictable, so it moved messages to
a distributed store optimised for writes. That store grew to trillions of
messages. It also showed why the time window in the partition key matters:
a single very large or very busy partition slows down the whole cluster.

=== Event log and search

The message broker becomes an event log that keeps events after they have
been delivered. A service added later, such as recommendations, can then
read the whole history instead of starting empty. The search index runs with
replicas that share the load of search queries.

=== Sharding the databases

If a service database outgrows a single primary even with read replicas, it
is split into shards by key, such as `userId` or `playlistId`. Each shard
holds a part of the data and handles its own writes. At the expected scale
this is unlikely to be needed, but the design allows it, because no service
reads another service's database.

#diagram("diagrams/scaling-stage3.svg",
  [Stage 3: specialised components]) <fig-stage3>

== Summary

#table(
  columns: (auto, 1fr, 1fr, 1fr),
  table.header([Part], [Stage 1], [Stage 2], [Stage 3]),
  [Gateway], [one instance, HTTPS and WebSocket],
    [several HTTPS instances; WebSocket moves to a Connection Service],
    [unchanged],
  [Connections], [inside the gateway],
    [several connection nodes; the session owner sends to the right nodes],
    [publish/subscribe fan-out from a shared store],
  [Session state and ordering], [one instance, in memory],
    [one owner per session, chosen by consistent hashing; failover from
     snapshots],
    [shared in-memory store; atomic compare-and-set as the sequencer],
  [Stateless services], [one instance each], [several instances behind a
    load balancer], [unchanged],
  [Databases], [one per service], [read replicas], [caches in front;
    sharding by key if needed],
  [Chat storage], [own database], [own database with read replicas],
    [distributed store optimised for writes],
  [Events], [message broker], [partitioned by key],
    [event log that keeps history],
  [Audio], [file storage with signed links], [unchanged],
    [edge delivery close to listeners],
  [Search], [search index], [unchanged], [index replicas],
)
