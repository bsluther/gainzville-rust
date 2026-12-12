### Chapter 1: Introduction

0:01

1 second

All right, good morning everybody. Uh, so my name is Will. I work at Foundation DB. If you haven't heard of us, we make

0:08

8 seconds

a scalable and fault tolerant database with acid transactions. I'm not here to talk about that today though. Uh, instead I'm going to talk about

0:15

15 seconds

simulation testing and why it might make your life easier. So I want to start with an observation which I hope

0:22

22 seconds

everybody here agrees with which is that debugging distributed systems is preferable to sticking a fork in your

### Chapter 2: Debugging Distributed Systems

0:29

29 seconds

eye. Uh but not that preferable. It's actually like it's actually surprisingly close. Um and people will tell you a lot

0:38

38 seconds

of reasons why this is true. Uh one of the most common ones I hear is it's because they're complicated. And I'll I'll grant that it's true. They are

0:46

46 seconds

complicated and debugging complicated stuff is harder than debugging simple stuff. But I want to propose that this

0:54

54 seconds

is not the real reason why they're really hard to debug. Um so to to look at the real reason, let's look at a super simple example. So we've got a

### Chapter 3: A Simple Example

1:03

1 minute, 3 seconds

server on the left here and a server on the right here. And the server on the right is going to send a packet to the server on the left. And this is a

1:11

1 minute, 11 seconds

nonitem potent packet. That means if it gets received twice, it has a different effect than if it gets received once.

1:18

1 minute, 18 seconds

And the server on the left has a bug in it, which is it doesn't check how many times the packet's been received. But you know, this bug is never manifested.

1:25

1 minute, 25 seconds

It's asymptomatic because, you know, networks always work, right? So server on the right sends a packet and it gets lost in a time warp because ne networks

1:34

1 minute, 34 seconds

are mysterious. You know, somebody misconfigured a switch, some berserk router sent it to China. Um, and sooner

1:41

1 minute, 41 seconds

or later like a retry happens like you hope a distributed system would do. And then this packet emerges from the time warp and everything catches fire and explodes. You lose your data.

1:52

1 minute, 52 seconds

Everything's a disaster. And you're like, "Oh, goody. I get to debug this now." So you set everything up again and you run your system again and this time

2:01

2 minutes, 1 second

it works fine. And you're like, "Okay, I got to get to crash again so I can debug it." So you set up again and it works

2:08

2 minutes, 8 seconds

fine. and it may just keep working fine because this random network, this network condition here was super transient and super rare and dependent

2:16

2 minutes, 16 seconds

on ridiculously precise timings. Um, you can never get it to show up again. It is going to show up again probably on a

2:23

2 minutes, 23 seconds

client site, right? Um, but you can't make it happen. You can't track down the bug. And even worse, once you think

2:31

2 minutes, 31 seconds

you've fixed the bug, you can't verify that you've actually fixed it. So, one more example, uh, just to build our intuition here, right? Same setup.

### Chapter 4: Another Simple Example

2:38

2 minutes, 38 seconds

Server on left, server on the right.

2:40

2 minutes, 40 seconds

Server on the right is going to send two packets.

2:43

2 minutes, 43 seconds

It sends them like in order. Packet A and then packet B. It's not in its contract that it has to send them in that order. It's just like we're normal

2:52

2 minutes, 52 seconds

human beings, right? So when we program sending two packets, we type like send A then send B. We don't type, you know, roll a dieice, 50% chance, send A, send B, then 50% chance send B, send A.

3:03

3 minutes, 3 seconds

That's not what humans do. Uh so it just always happens to send them A and then B. Well, unfortunately, the server on the left thought that that was the

3:11

3 minutes, 11 seconds

contract. Thought that that always did happen. Well, you see where this is going now. A gets lost in a time warp. B

### Chapter 5: The Real Problem

3:18

3 minutes, 18 seconds

shows up first, then A, then the world explodes. Uh, good luck ever debugging this. So, the real So, the the I mean,

3:27

3 minutes, 27 seconds

the surface level problem is that we have no repeatability in our debugging.

3:31

3 minutes, 31 seconds

The real problem is that the messy dirty universe has intruded on our beautiful pristine land of pure functions, right?

3:39

3 minutes, 39 seconds

Like the execution history of this system is not a pure function of its inputs. There's a source of entropy, a source of randomness which you do not

3:48

3 minutes, 48 seconds

control, which is the network. Um this problem is especially apparent in distributed systems but you can get the same kinds of bugs just replace all the

3:57

3 minutes, 57 seconds

words uh with like threads or disks or you name it. Um so so this is the

4:04

4 minutes, 4 seconds

problem and this was like a super bad problem for us because we make a distributed database that tries to provide a meaningful guarantee to its

4:12

4 minutes, 12 seconds

users. Um acid is not a property of a system that emerges by accident. right there. There are a lot of ways of

4:21

4 minutes, 21 seconds

getting that wrong. A lot more ways of getting it wrong than getting it right.

4:24

4 minutes, 24 seconds

And what's really scary is that there are many more ways of getting it right and then having it fail as soon as

4:31

4 minutes, 31 seconds

something unexpected happens than there are of getting it right and having it stick and be right. The second problem is that we make a database. Like if we

4:39

4 minutes, 39 seconds

just made a web server or a cache or something, we'd be like, "Whatever, dude. Nuke the VM, start a new one." Turns out people aren't like philosophical like that about their

4:47

4 minutes, 47 seconds

data. Um I don't know why they get really upset when you tell them to do that. So we basically decided if we couldn't solve this problem, we

4:55

4 minutes, 55 seconds

shouldn't even bother trying to build a database. Um so we did solve the problem. So the thing that that the company did was we didn't write a

5:03

5 minutes, 3 seconds

database. We started by writing a simulation of a database, a totally deterministic simulation. And then once

5:10

5 minutes, 10 seconds

we'd exhaustively debugged that, we were like, "Okay, now we can write a database, which is just that plus talking on networks and talking to discs

5:17

5 minutes, 17 seconds

for real." Um, for actually a couple years there was no database. There was just a simulation. That probably sounds totally insane. I promise you it's more

5:26

5 minutes, 26 seconds

insane than you think it is. Um, we're talking about simulating not just a process, but an entire network of

5:33

5 minutes, 33 seconds

communicating processes plus all the interactions they have with their environment with discs, with OSS,

5:40

5 minutes, 40 seconds

with networks, all within a single virtual process or a single physical process, many virtual processes. Um,

5:49

5 minutes, 49 seconds

that sucks. It's really hard to do. It turns out to create some real software engineering challenges. So, let me run through those quickly, sort of what they

### Chapter 6: Prerequisites

5:57

5 minutes, 57 seconds

are in theory, and then I'll talk about how we address them and how you might address them. Um, the first is you need something that I'm going to call singlethreaded pseudo concurrency. It's

6:05

6 minutes, 5 seconds

a bit of a mouthful. So, let me unpack that. This the I mean, like conceptually, right, like you're trying to simulate many many different things

6:13

6 minutes, 13 seconds

all happening at the same time plus all the machinery around them that's making them think they're talking to each other. Uh, so you're going to need something that looks a little bit like

6:20

6 minutes, 20 seconds

concurrency. It can't actually be concurrent though because if it were actually concurrent you would now have a source of nondeterminism which we just

6:29

6 minutes, 29 seconds

like sought to extterate right um like I just said like all these problems happen again with threads so we can't do it with threads we can't do it in more than

6:37

6 minutes, 37 seconds

one process we have to do it in one process it's really easy in some languages it was really hard in the one we picked um the next thing you need is

6:47

6 minutes, 47 seconds

a simulated implementation of all the ways in which your processes can talk to the rest the universe. I think it's pretty clear why you need that.

6:53

6 minutes, 53 seconds

Basically, all that randomness, all that entropy needs to be randomness and entropy that you put there on purpose.

6:59

6 minutes, 59 seconds

And then the last thing you need, sounds kind of dumb, but the processes you're simulating themselves need to actually be deterministic. And it, you know, if

7:07

7 minutes, 7 seconds

you get one and two right, three is usually not that bad, but there's some ways of shooting yourself in the foot here. So, I I'll talk about those. Um,

### Chapter 7: Flow

7:15

7 minutes, 15 seconds

right. So, so the way we tackled one was maybe a little bit insane. Uh we knew that we couldn't do this with threads

7:22

7 minutes, 22 seconds

for the reasons I've already said. Co- routines have their own issues. That basically left callbacks

7:29

7 minutes, 29 seconds

and we also knew that we wanted to write in C++ because you know it's fast.

7:35

7 minutes, 35 seconds

So you know the problem here this is a little bit of a dilemma cuz callbacks plus C++ is like a nightmarish hellscape. Um it was not something that

7:44

7 minutes, 44 seconds

we wanted to deal with. what we needed were higher level primitives um some abstractions that we could actually reason about that we could actually

7:53

7 minutes, 53 seconds

write and actually read. So the way we did this was we created something called flow which is sort of halfway between a

8:01

8 minutes, 1 second

library and a new language. Um it's a syntactic extension to C++ which lets you use actor model concurrency um with

8:09

8 minutes, 9 seconds

the physical implementation totally singlethreaded entirely in callbacks. um that's done via a sort of scare quotes

8:18

8 minutes, 18 seconds

compilation step. Um you could call it a pre-processing step. I don't know. It's a compiler whose target is C++. Let's say that. Um so it lets you write things

### Chapter 8: Actor

8:27

8 minutes, 27 seconds

like this. This is like the simplest possible actor you could write. I guess it's like an asynchronous adder. It takes a future float and a float. It

8:35

8 minutes, 35 seconds

waits for the future to become ready. It returns the sum. Uh there's two things you should immediately notice about this. The first is that this actor keyword is not C++. you feed that into

8:43

8 minutes, 43 seconds

your compiler, it'll yell at you. Um, this tells the flow compiler that what follows is an actor definition and it should treat it as an actor and generate

8:51

8 minutes, 51 seconds

an actor from this. Uh, the second thing you might notice here is that this return type is wrong, right? It's declared to return a future of float,

8:59

8 minutes, 59 seconds

but this sure looks like it's just returning a plain ordinary float. That's because this function body is not going to appear anywhere in your program. It's

9:07

9 minutes, 7 seconds

almost like declarative. You're telling the actor compiler what you want to have happen. What's actually going to happen is it's going to generate uh a new

9:14

9 minutes, 14 seconds

function and a new class and the function is immediately going to return a future which will become ready as soon as the actor is done executing and as

9:23

9 minutes, 23 seconds

soon as everything asynchronous is finished happening. Um here's a tiny tiny amount of the generated code that it produces. So the async add function

9:33

9 minutes, 33 seconds

gets redefined or defined for the first time. It gets constand modifiers stuck on its parameters. those parameters get passed into the constructor of a class

9:42

9 minutes, 42 seconds

which is totally generated. Um that class returns immediately. Um and the implementation of the actor gets broken

9:50

9 minutes, 50 seconds

up across methods in the class. So every time there was one of these like wait statements where we're waiting for some asynchronous process to terminate that

9:59

9 minutes, 59 seconds

means a function in the class is going to end and it's going to set a call back on that future and the callback's going to point to the next part of the actor

10:07

10 minutes, 7 seconds

and then it's going to yield immediately to a centralized so that the rest of your program can continue running. Um

10:14

10 minutes, 14 seconds

[snorts]

10:15

10 minutes, 15 seconds

at the very end here's some callback junk it generated. uh at the very end it's gonna it's gonna fulfill that

### Chapter 9: callback junket

10:22

10 minutes, 22 seconds

future that you were holding with the promise that it holds on to and then it destroys itself and cleans itself up and blah blah blah. Um and yeah, so it's

10:30

10 minutes, 30 seconds

pretty nice. You get to write actors, you know, you get to write this, but it all happens in one thread and it can still be super asynchronous. Uh and it's

### Chapter 10: ring benchmark

10:38

10 minutes, 38 seconds

also pretty fast. So here are some numbers that you should take with a gigantic grain of salt. Um, this is a

10:47

10 minutes, 47 seconds

benchmark called the ring benchmark. It was invented by that guy who just uh who just gave the previous talk, Joe

10:54

10 minutes, 54 seconds

Armstrong. Uh, basically you get a ring of actors, n of them, and they're all lined up in a big ring, and they pass a message one to the other, and it goes

11:02

11 minutes, 2 seconds

all the way around the ring, and you do that m times. And these were some numbers. So, uh, two reasons why you

11:08

11 minutes, 8 seconds

basically shouldn't believe this. One is that the numbers that weren't flow were numbers that other people ran that we found on the internet and we think they

11:16

11 minutes, 16 seconds

probably did a good job running their own systems, but we have no idea. Um, the second reason is that it's kind of a simplistic benchmark. I hope Joe

11:24

11 minutes, 24 seconds

Armstrong's not here, is he? Okay, it's kind of a dumb benchmark. Like

11:28

11 minutes, 28 seconds

[laughter]

11:30

11 minutes, 30 seconds

like I mean it doesn't I mean it's an okay benchmark, but it doesn't actually model like what real distributed actor

11:36

11 minutes, 36 seconds

systems do very much. Um, and in fact, we've found that as you make actors more and more complicated and have like way

11:44

11 minutes, 44 seconds

more asynchronicity in the body of the actors, flows relative advantage decreases considerably. Um, although we don't have nice numbers from other

11:53

11 minutes, 53 seconds

people to compare that against. So, that's one reason why we're currently writing flow 2 uh to try and try and make that a little faster. But anyway,

12:00

12 minutes

um, assuming you're not using C++, you don't have to do anything near that crazy, but we did. Um, so the next thing

### Chapter 11: network simulation

12:08

12 minutes, 8 seconds

conversely is something that might be hard for most of you but was super easy for us. So we already had a multiplatform program. So we had nice

12:15

12 minutes, 15 seconds

like abstracted out interfaces for talking to disks, talking to networks, etc., etc. And so we could just drop in a new implementation right next to

12:23

12 minutes, 23 seconds

those. So you've got like your Unix network code and your Windows networking code. And so we added some simulated networking code. Um, that was not too

12:30

12 minutes, 30 seconds

bad. And so if it's a simulated network then like when you try and make a network connection instead of actually making a network connection it

12:37

12 minutes, 37 seconds

initializes a C++ class which has got some internal state and some buffers and like if somebody sends to it then it's

12:45

12 minutes, 45 seconds

going to wait for a little while to simulate latency on the setting sending side. It's going to wait for a little while to simulate latency on the receiving side. Then it's going to copy

12:53

12 minutes, 53 seconds

some bytes around and then it's going to make the receiver know that like there's some bytes available. Um, so one kind of cool thing here in the read method, and

13:02

13 minutes, 2 seconds

I'm going to talk a lot more about this later, is there's this call here to roll random close. And that gets into sort of

13:09

13 minutes, 9 seconds

the fun part of this talk, uh, which is how we try to turn up bugs. So this is just a a taste. Basically, every time

13:16

13 minutes, 16 seconds

you try and read from the simulated network, there's a chance that something terrible will happen. So, we roll a random number and if you get unlucky,

13:25

13 minutes, 25 seconds

then we roll some more random numbers and then there's a chance that your peer is just going to close the connection.

13:30

13 minutes, 30 seconds

There's a chance that you're just going to close the connection. There's a chance that you don't know what happened and the connection just fails and you receive an error when you try and read.

13:37

13 minutes, 37 seconds

Um, so this is like how we try to smoke out any code in our system that might have been assuming the network was

13:44

13 minutes, 44 seconds

reliable, which is a very foolish thing to assume. Um, but this is just the start. it gets a lot more fun. So then the last thing you need is determinism.

### Chapter 12: Determinism

13:52

13 minutes, 52 seconds

Uh this sounds brain dead easy, right?

13:54

13 minutes, 54 seconds

Like like we don't like usually try and write our processes to be non-deterministic. Nevertheless, it shows up all the time. So the obvious

14:02

14 minutes, 2 seconds

example is if you ever have a random number in your program. So for instance, in exponential backoff, we use random numbers. Uh then you're going to have to

14:11

14 minutes, 11 seconds

make sure that that random number comes from a pseudo random number generator which you control, which you seated. And

14:18

14 minutes, 18 seconds

then the seed of that random number generator becomes part of the input of the program. Right? So, so that's fine.

14:25

14 minutes, 25 seconds

Okay, it's a little weird, but we can do that. Have you ever checked the time in an if statement?

14:33

14 minutes, 33 seconds

If so, your program just became non-deterministic.

14:36

14 minutes, 36 seconds

Have you ever checked how much disk space you have free? Like again, like nondeterministic now, like running it two different times uh could produce totally different execution histories.

14:48

14 minutes, 48 seconds

Um, our programmers are trained to recognize this stuff and to try and avoid it and we still screw it up all

14:56

14 minutes, 56 seconds

the time. Uh, really all the time. And that's why we do one last thing which is some small percentage of our simulation

15:05

15 minutes, 5 seconds

runs. I think right now about 1% we actually run them twice and then we check uh one run them twice with the exact same inputs mind you. So the exact

15:13

15 minutes, 13 seconds

same things happen in the exact same sequence. And at the very end, we check those random number generators I mentioned and see what the next random number it would have generated would

15:22

15 minutes, 22 seconds

have been. And if those don't match exactly, we know there was a determinism failure and we go track that down. So this is obviously not an exhaustive

15:30

15 minutes, 30 seconds

check. You can break determinism and this will still work. Um but it guarantees that you'll find those problems sooner rather than later. Um,

15:39

15 minutes, 39 seconds

okay. So, you get three things that behave like that and you roll them together, not necessarily in the way that we did. Again, you may not be using

15:46

15 minutes, 46 seconds

C++ in which case this is probably a lot easier. Um, and you have something which can take a network of interacting processes

15:54

15 minutes, 54 seconds

uh and simulate them together in a totally totally deterministic way. So, uh that's where the fun begins.

16:02

16 minutes, 2 seconds

Um because the fun part is now we need to find bugs and so the way we do that is is is with these test files and these test files declare two types of things.

### Chapter 13: Finding Bugs

16:14

16 minutes, 14 seconds

Um one is a set of stuff that the system is going to try and achieve. That's this up here. And one the rest is a set of stuff that's going to try to prevent it

16:22

16 minutes, 22 seconds

from achieving that. So in this case we've declared that we're going to try and do a cycle test. A cycle test is

16:29

16 minutes, 29 seconds

where we insert a ring of keys and values into the database. So they're each pointing to the next one, like value one's pointing to key two, so on.

16:38

16 minutes, 38 seconds

And then we begin executing transactions concurrently, in this case, a thousand per second. And they're all going to run at the same time. And each transaction

16:46

16 minutes, 46 seconds

is going to mutate the keys and values in the database. And it's going to do that subject to a constraint, which is

16:53

16 minutes, 53 seconds

that each transaction taken as a whole preserves the ring. It may reorder stuff, it may move stuff around, but the ring as a whole will stay intact. Um, so

17:02

17 minutes, 2 seconds

this is super cool because it gives us an invariant that we can check at the e at the end that's super easy to tell whether acid was violated, right? So

17:11

17 minutes, 11 seconds

like if there was an atomicity failure, one of those transactions would partially execute and the ring would be broken. or if some of these transactions clobbered each other and there was a

17:18

17 minutes, 18 seconds

lack of isolation again the ring would break or it would get shorter or get longer or something. So that's just like a cool a cool like easy way of telling

17:26

17 minutes, 26 seconds

if there was a failure um that is not of the like you know it crashed kind. Um and then the last thing you'll note in that cycle definition is that we're only

17:35

17 minutes, 35 seconds

expecting to complete 1% of these and that's because of the rest of the file.

17:40

17 minutes, 40 seconds

Uh so so the next thing here is we're going to do some random clogging. That's where we take these simulated network connections like the ones I showed you

17:47

17 minutes, 47 seconds

and at random or pseudo randomly deterministically next time it'll happen the exact same way if you run with the same inputs. We're just going to stop them and prevent them from sending or

17:56

17 minutes, 56 seconds

receiving packets. Try and flush out things of the sort that you saw in that very first slide. Um this clogging has

18:03

18 minutes, 3 seconds

the swizzle flag set. Swizzling is sort of like clogging plus+. I guess it's uh where you take a a subset of the network

18:12

18 minutes, 12 seconds

connections and you stop them like on a rolling basis and then you bring them back up in reverse order and for reasons

18:19

18 minutes, 19 seconds

that we totally don't understand this is better at finding bugs than normal clogging. Uh it's kind of scary.

18:26

18 minutes, 26 seconds

So the next thing the next thing we do here is uh is called is called attrition in this test. Attrition is just powering stuff off. Sometimes we power stuff back

18:35

18 minutes, 35 seconds

on. In this case we do. We're going to kill 10 machines total over the course of the test and we're going to leave three on at any given time. So hopefully

18:43

18 minutes, 43 seconds

if there's some power safety problem that'll turn it up. Uh the last one here is actually by far the most evil even though it looks kind of innocuous.

18:50

18 minutes, 50 seconds

Sometime in those 30 seconds we're going to change the configuration of the database.

18:55

18 minutes, 55 seconds

And uh this particular configuration change is designed to provoke a coordination change which means that the

19:02

19 minutes, 2 seconds

cluster is going to have to execute multipaxos and it's going to be doing that while network connections are randomly clogged while machines are going down and

19:10

19 minutes, 10 seconds

rebooting left and right and while it's trying to get a thousand transactions done per second. So you know if there's a bug in our Paxos hopefully we'll find

19:17

19 minutes, 17 seconds

it. Um yeah and we do a crap ton of other stuff too. Uh, so this one's like really nasty. Instead of just killing

### Chapter 14: Other Stuff

19:25

19 minutes, 25 seconds

machines, we sometimes set them in a state where like sort of trying to simulate them gradually failing. All

19:34

19 minutes, 34 seconds

future system calls have like a 1% chance of returning an error. So then the cluster we get to find out like if it's smart about like detecting that and

19:42

19 minutes, 42 seconds

like quarantining it and destroying it before it infects everything else. Um, it tests graceful shutdown, tests a lot

19:49

19 minutes, 49 seconds

of good stuff like that. Um we also have like a uh our database has a concept of locality you know it can be aware of

19:56

19 minutes, 56 seconds

your rack topology or whatever and of where your WAN links are and so the simulation knows that too. Uh so we can simulate just you know killing an entire

20:03

20 minutes, 3 seconds

data center see if that was really durable. Uh we also simulate dumb CIS admins which totally don't exist in the

20:10

20 minutes, 10 seconds

real world. Um, so one thing we can do is just instantly atomically swap the IP addresses of two machines and see what

20:18

20 minutes, 18 seconds

happens. Or we can instantly copy the data files from two computers onto each other and just swap them, just switch

20:25

20 minutes, 25 seconds

their hard drives and see if that results in any data loss. Uh, so that's tons of fun. This is just a random sample. Uh, like one of the most fun

20:34

20 minutes, 34 seconds

parts of my job is thinking up new and creative ways of torturing our database and then implementing that in simulation. uh and it's oodles of fun.

### Chapter 15: The Problem

20:42

20 minutes, 42 seconds

So uh now we get to the basic problem with this whole approach which is you have some set of machines out there

20:51

20 minutes, 51 seconds

which are diligently chugging through simulations exploring the space of all possible inputs and the space of all possible failure modes which as we

20:59

20 minutes, 59 seconds

learned just a second ago is very large but still you're exploring it and you're hoping that you find the bugs. Um, so the interesting fact is you have

21:08

21 minutes, 8 seconds

customers hopefully and your customers are running your distributed systems on

21:14

21 minutes, 14 seconds

buggy, crashy, faily, grossly underprovisioned, totally improperly configured hardware.

21:22

21 minutes, 22 seconds

Um, and they're doing insane things to it, by the way. And PS, if it breaks, it's your fault. Um, so they are also

21:30

21 minutes, 30 seconds

exploring the space of all possible inputs and failure modes and hopefully you have many orders of magnitude more customers than you have machines in your

21:39

21 minutes, 39 seconds

test lab. And so the question is how on earth can you possibly hope to explore that space more quickly than your

21:46

21 minutes, 46 seconds

customers do? Um, another way of thinking about this is you need to find more bugs per CPU hour than the real world uh by many orders of magnitude

21:55

21 minutes, 55 seconds

which is hard. So, there's a couple ways we try to do that. Um, I'm interested to hear what you all think about this since it's definitely an ongoing problem. One

### Chapter 16: Solutions

22:04

22 minutes, 4 seconds

way we do it is just we make things fail a lot more often, right? So, like you saw that our connections drop like pretty regularly. Um, I don't know in

22:12

22 minutes, 12 seconds

the real world, how often does a disc fail? Like every two or three years if it's under heavy load or something. We make them fail like every two or three

22:20

22 minutes, 20 seconds

minutes. So that means hopefully if there's a bug in our like disk failure handling code, we have many more disk failures per CPU hour than the real

22:28

22 minutes, 28 seconds

world gets. And so we find it faster than our customers would. Um, another thing we can do which is kind of cheating, but that's the name of the game here is uh is speed up time, right?

22:40

22 minutes, 40 seconds

So there's a lot of time when the cluster is just sort of sitting around being quiescent or it's trying to recover from something and there's some hard number of seconds it's waiting for

22:48

22 minutes, 48 seconds

something to happen. uh when we're in that kind of a state, we can just speed up time and make many more sims pass per

22:56

22 minutes, 56 seconds

real world second than we did before, so long as we have the computing power on a single core. Um so that's another trick.

### Chapter 17: Bugfication

23:05

23 minutes, 5 seconds

Um okay, so another thing we do is called bugification. That's that's a an in-house term. I'm sure everybody else does this but calls it something else.

23:12

23 minutes, 12 seconds

So the so the intuition here is if you remember those first examples I gave you, they were both ba the basic problem

23:20

23 minutes, 20 seconds

there was that there was an asymptomatic bug, right? The computer on the left actually didn't understand the contract of the computer on the right. It was

23:28

23 minutes, 28 seconds

always a bug. It just took something exceedingly rare to make it show up.

23:33

23 minutes, 33 seconds

Well, if you have deterministic simulation and you're exploring that space of all possible failures, you know, you hope that it will show up eventually, but wouldn't it be nice if

23:41

23 minutes, 41 seconds

it you didn't have to wait for something really weird to happen for it to show up? And so the idea here is you do just that thing which I said programmers

23:49

23 minutes, 49 seconds

never do, which is sometimes randomly change what your code does. Um, so in

23:56

23 minutes, 56 seconds

the first example, you might have written something and bugify is just a macro, right? it expands to like do this if you're in simulation with probability

24:04

24 minutes, 4 seconds

something small um and we compute a hash on the line number and stuff anyway um right so you would say something like if

24:13

24 minutes, 13 seconds

bugify send packet B and then send packet A just to make sure that any consumer of that interface really understood what that interface did to

24:21

24 minutes, 21 seconds

make sure that the like space of things that the interface did was not like a very narrow subspace of the set of

24:29

24 minutes, 29 seconds

things that it could Um, so here are just two more examples from our code. You know, sometimes don't send everything you've got ready to send. Here's one where if we're

24:37

24 minutes, 37 seconds

bugifying, we just never send a timeout, you know, cuz like timeout might never show up. It would really suck if the other person on the other end of here

24:45

24 minutes, 45 seconds

were counting on that timeout for some reason. And you know, we do this in other ways, too. Um, okay. So, the last thing relates to one of my favorite

### Chapter 18: Hearst Exponent

24:54

24 minutes, 54 seconds

topics. It's called the Hurst Exponent uh which was first described in the 1951 edition of the transactions of the

25:02

25 minutes, 2 seconds

American Society of Civil Engineers which I own a copy of because I'm a huge nerd and it was described in this article long-term storage capacity of

25:10

25 minutes, 10 seconds

reservoirs by Harris Hurst. So Hurst was a British civil servant who was sent to

25:19

25 minutes, 19 seconds

Egypt to study the dams and reservoirs on the Nile. And he uh noticed that the

25:27

25 minutes, 27 seconds

previous generation of engineers had designed these dams and reservoirs so they wouldn't explode unless there was a 100red-year flood and they wouldn't run dry unless there was a 100-year drought.

25:38

25 minutes, 38 seconds

Seems pretty sensible. Um, so then Hurst noticed that the 100-year flood and the 100-year drought were happening about once every 15 years.

25:47

25 minutes, 47 seconds

And that was interesting. And what he figured out was that the previous generation of engineers, and we're all going to snicker at this, but don't

25:55

25 minutes, 55 seconds

because people in finance did this up until 2008, uh, had assumed that every

26:02

26 minutes, 2 seconds

rain or not rain event was an independent trial and they were totally uncorrelated, right?

26:09

26 minutes, 9 seconds

But of course this is a total lie. This is not real. Um in the real world the probability of rain on Wednesday given rain on Tuesday is slightly higher than the probability of rain on Wednesday.

26:20

26 minutes, 20 seconds

You know full stop. Um they're not independent at all. And the Hurst exponent is a way of quantifying that lack of independence. So you know when

26:29

26 minutes, 29 seconds

you have independent trials like that what you get is a Gaussian probability distribution which falls off very very quickly in the tails. Um when you take

26:37

26 minutes, 37 seconds

into account the fact that the Hurst exponent could be not 1/ half you get a broader class of distributions called

26:44

26 minutes, 44 seconds

stable parician distributions um and the Hurst exponent is the exact reciprocal of the alpha parameter of these guys. So

26:52

26 minutes, 52 seconds

alpha of two corresponds to a Hurst exponent of 1/2 which is a Gaussian. But if the Hurst exponent gets bigger than a half then all of a sudden you have

27:01

27 minutes, 1 second

something that's not a Gaussian that has way more space in the tails. Um, that means that high sigma events or events

27:08

27 minutes, 8 seconds

that naive theory would predict are high sigma are going to happen way way way more often. Okay, what on earth does that have to do with distributed

27:17

27 minutes, 17 seconds

systems? The answer is hardware failures are not independent random events. Okay, you all know this in your guts, right?

27:26

27 minutes, 26 seconds

Like if a hard drive fails in a rack, what is the first thing you do? Oh my god, check every other hard drive in that rack. Um, it could have been in a

27:34

27 minutes, 34 seconds

bad batch. There could have been some bad maintenance there. There could be a humidity problem in the data center.

27:40

27 minutes, 40 seconds

Like everybody knows this intuitively even if they don't actually do what it implies all the time. Um the problem is

27:49

27 minutes, 49 seconds

that multiple cascading failures which a non-naive approach to statistics tells us are much more likely than a simple

27:57

27 minutes, 57 seconds

naive Gaussian would predict are among the very very hardest things to test in real world physical testing. Like

28:05

28 minutes, 5 seconds

getting a whole bunch of hardware all set up to like fail in like some randomly totally terrible together way is challenging. But in simulation, you

28:14

28 minutes, 14 seconds

can do it really easily. And we do. And we absolutely manipulate the Hurst exponent and try and simulate as many of these multiple cascading failures as we

28:23

28 minutes, 23 seconds

can because we know that they're going to happen in the real world. A lot. Um, so you put that all together, we estimate we've run the equivalent of

### Chapter 19: Simulation Runs

28:31

28 minutes, 31 seconds

trillions of real world CPU hours worth of tests. We can run 5 to 10 million simulation runs per night on our

28:38

28 minutes, 38 seconds

cluster. Um each one of those simulates an entire cluster behaving anywhere between call it five minutes

28:46

28 minutes, 46 seconds

and an hour or two um depending on the test and then plus all that bugification and speeding up time and everything else

28:53

28 minutes, 53 seconds

and we've been doing this for years. Uh so we've we've done a lot of testing. So there's some bad news though which is that we've totally broken debugging. Um,

### Chapter 20: Debugging

29:03

29 minutes, 3 seconds

so you all already know that stepping through code that is laced and infused

29:09

29 minutes, 9 seconds

with callbacks is horrible. Um, if you were to take a traditional debugging approach to a deterministic simulation

29:17

29 minutes, 17 seconds

of your callback infused code, that'll be much worse. So you're going to have multiple sort of callback infected monstrosities all interacting,

29:26

29 minutes, 26 seconds

coexisting in the same process that you're attached to, plus all the simulation code around them that's trying to convince them that they're secretly talking to each other. Um, it's

29:35

29 minutes, 35 seconds

insanely challenging. We do have people who are really good at debugging who are able to like step through like two or three levels of the stack doing this and

29:43

29 minutes, 43 seconds

like we're all in awe. Uh, the rest of us cannot. Um, so what you're left with is basically print f. Uh, which sounds

29:54

29 minutes, 54 seconds

pretty horrible and barbaric. Uh, and I'll be honest, it is. Um, but it's actually not that bad when you have

30:02

30 minutes, 2 seconds

deterministic simulation and you know that if you rerun the simulation with the exact same inputs, the exact same set of stuff will happen in the exact

30:11

30 minutes, 11 seconds

same order at the exact same times. that lets you put in non-spammy print fs that depend on conditions that you know will be fulfilled next time. It lets you

30:20

30 minutes, 20 seconds

gradually like work your print fs deeper into something kind of, you know, corner the bug and then kill it. And then, you know, once you've killed it, it lets you know that the bug didn't repeat.

30:30

30 minutes, 30 seconds

Although there's a subtlety there that if I have time, I'll get to maybe in questions. Um, okay. So, that's cool.

### Chapter 21: Simulation is Wrong

30:40

30 minutes, 40 seconds

But there's still a nightmare case which is that our simulation is wrong.

30:45

30 minutes, 45 seconds

Uh there's at least two ways that a simulation can be wrong. One is it's not

30:52

30 minutes, 52 seconds

brutal enough. There is some pattern of failures which can happen in the real world and which does not happen in our

31:00

31 minutes

simulation. And you know we don't think that's true but who the hell knows? Um networks are weird scary things. Uh so

31:10

31 minutes, 10 seconds

that's one problem. Another problem is we may just misunderstand the contracts of the operating systems, right? Like

31:18

31 minutes, 18 seconds

f-sync might mean something different than we thought it did. I actually have a funny story about that. Um not now though. Uh or you know you're porting to

31:26

31 minutes, 26 seconds

a new platform and like some system call that you thought you know was given the same name confusingly enough actually has a slightly different slightly

31:34

31 minutes, 34 seconds

different guarantee. um that could be a really big problem or the OS has a bug, right? That could be a big problem, too.

31:42

31 minutes, 42 seconds

You know, the simulation is only as good as our understanding of what the operating systems and the hardware actually do. So, to solve both, well, to

31:50

31 minutes, 50 seconds

try and catch both of these kinds of problems with simulation, we have this backup cluster which we call sinkhole.

31:57

31 minutes, 57 seconds

So, sinkhole is um a bunch of little little server motherboards. These are like real ser they're kind of cute, but they're they're real server motherboards

32:05

32 minutes, 5 seconds

with ECC RAM and the whole whole shebang. Um, and they're all hooked up with like Cat 5 uh and through a bunch of switches. And both the switches and

32:14

32 minutes, 14 seconds

the motherboards are all connected to programmable network power supplies, right? Oh, yeah. You see where I'm

32:21

32 minutes, 21 seconds

going? So, then we just program these things to turn on and off all night while our database is running. um in the

32:29

32 minutes, 29 seconds

hopes that you know we'll find something. And what we've found is that network power supplies suck. They burn out after like 2 days. It's a giant pain in the ass. Then we have to buy more.

32:39

32 minutes, 39 seconds

We've run through hundreds of these things. Um also SSDs don't like it when you toggle their power on and off really fast. That's a little bit more

32:48

32 minutes, 48 seconds

expensive. Um we're really proud to say though that we've actually never found a bug in our database doing this. uh which makes us

32:55

32 minutes, 55 seconds

think that simulation is is doing a pretty good job. I said I never found a bug in our database doing this. Um we have found bugs in other people's

### Chapter 22: Simulation Cant Test

33:03

33 minutes, 3 seconds

software. Um so this is the other thing right that simulation can't test and that's a real danger. So software that

33:11

33 minutes, 11 seconds

we didn't write software that wasn't written in flow uh but that's part of our stack we cannot test in simulation.

33:18

33 minutes, 18 seconds

So early early versions of foundation DB use zookeeper for uh maintaining coordination state. We found a power safety bug in Zookeeper with a precursor

33:27

33 minutes, 27 seconds

to Synhole. Um, we reported it, they fixed it. That was awesome. But that experience was so traumatic and kind of scary that we ripped it out of our stack

33:36

33 minutes, 36 seconds

and wrote our own Paxos. That's written in Flow. It runs under simulation. So like now we're like a little more chill

33:43

33 minutes, 43 seconds

about that. Also deploying Java is a pain. Um, this one's kind of funny. So we once did

33:50

33 minutes, 50 seconds

a sinkhole run. We installed our database on all these computers, started them all up and running, and then just like started killing the power left and right. And one of the processes didn't come back up. And we were like, "What?

34:01

34 minutes, 1 second

That can't happen. Our database is power safe." So, we dug into it a little bit, and we found out that the data files had

34:08

34 minutes, 8 seconds

all been durably synced and logged to disk. They were right there. The configuration files for the database were like non-existent or corrupt or something cuz apt had not called F-Sync.

34:19

34 minutes, 19 seconds

Uh, so then the database process came back up. It was like, "Oh, no configuration file. I must be a new process. Oh, wait. There's data here.

34:26

34 minutes, 26 seconds

Oh, no." And it panicked. Um, so that was that was fun. Okay, I've talked for a long time. Let me let me wrap up here.

### Chapter 23: Failures

34:35

34 minutes, 35 seconds

Uh, despite all that we're doing, you know, that space of all possible failures is very very very large. And so we have to explore systematically, but there's all kinds of ways in which we

34:43

34 minutes, 43 seconds

fail to do that because we're humans. So here are just a few of the things that are on our mind uh that we worry about a lot.

34:50

34 minutes, 50 seconds

Um, one is, you know, we'd probably feel a lot better if we had the resources to have a couple employees whose job was just to introduce bugs. Um, and see if

34:58

34 minutes, 58 seconds

they make it through simulation and then if it does, then that's a bug report against the simulation framework. Um,

35:05

35 minutes, 5 seconds

another thing is more hardware. So, like this is kind of weird. I feel like we've entered like a new like phase in the

35:12

35 minutes, 12 seconds

relationship between man and machine. Uh because if you look at the workflow of one of us, it looks like you make some changes to the program, you recompile,

35:20

35 minutes, 20 seconds

and then you run like 10,000 simulations, see if you did something obviously dumb, and then you hope that if you did something subtly dumb, you'll get caught that night when we run 10

35:28

35 minutes, 28 seconds

million. That sucks. Running 10,000 simulations takes like a minute or two or I don't know, a while. Um you lose

35:37

35 minutes, 37 seconds

your train of thought. It totally breaks your flow. Like this is why one reason why people use interpreted languages, right, is so you can even get rid of that compilation step. We've just

35:46

35 minutes, 46 seconds

massively increased cycle time uh of debugging or of coding. Uh and that's terrible. So if we added more hardware

35:54

35 minutes, 54 seconds

that might like weirdly like increase the productivity of all of our programmers, which is kind of not how it usually works if you think about it.

36:01

36 minutes, 1 second

It's kind of cool. Um so the the this one this number three is is the real nightmare. Um, so if you think about it,

36:10

36 minutes, 10 seconds

say I'm there, I'm writing writing some some programming, uh, and I write a bug and the bug is caught by the simulation framework.

36:20

36 minutes, 20 seconds

I have just immediately gotten negative feedback.

36:24

36 minutes, 24 seconds

Say I write another bug and it's not caught by the simulation framework. I get no feedback. So I am slowly but surely being trained to write the kinds

36:33

36 minutes, 33 seconds

of bugs that slip through our simulation framework.

36:37

36 minutes, 37 seconds

No, no, like you you're laughing, but this literally keeps our CTO up at night. Um, it's it's horrifying. Um, it sort of

36:46

36 minutes, 46 seconds

bears some resemblance to like antibiotic resistance in bacteria if you think about it. But like this is like a real concern. We are training our

36:54

36 minutes, 54 seconds

programmers to defeat the simulation framework. Uh, it's a nightmare. So, we thinking of a bunch of different ways of

37:01

37 minutes, 1 second

trying to fix this. One is have two simulation frameworks that operate on different principles and you

37:09

37 minutes, 9 seconds

know use one of them for like day-to-day debugging and like development and bounce against it all the time and the other one only use it when we're about

37:17

37 minutes, 17 seconds

to do a release and run millions and millions of simulations on that one and see if any bugs slip through the first one. And this is sort of like how we're trying to defeat antibiotic resistance, right? That's sort of the inspiration.

37:27

37 minutes, 27 seconds

Um that would be a lot of work though.

37:29

37 minutes, 29 seconds

So we're trying to think of other ways to do this. Let me know if you have any ideas.

37:33

37 minutes, 33 seconds

Um, then the last thing is just more real world testing, more stuff like sinkhole. We know we should do this, but we hate it because hardware is terrible.

37:43

37 minutes, 43 seconds

I have a co-orker who jokes that like every part of programming is fun except the parts that interact with networks, discs, or power supplies. And like

37:51

37 minutes, 51 seconds

that's now all he does. Um, you know, like yeah, sinkhole goes through a

37:58

37 minutes, 58 seconds

million programmable power supplies a week. It's terrible. The idea of having that times 10 gives me nightmares, but

38:05

38 minutes, 5 seconds

we all know that it's good for us. And like, you know, we're at the point where having a little bit more of that would probably give us a really good return.

### Chapter 24: Conclusion

38:14

38 minutes, 14 seconds

Um, okay. So, that's my talk. Uh, does anybody have any questions? Yeah.

38:20

38 minutes, 20 seconds

So, what you're doing here is really awesome. Uh, it kind of reminds me of Netflix.

38:27

38 minutes, 27 seconds

I was wondering if you taken a look at that for any also consider taking that approach like yeah this is all funstruction.

38:39

38 minutes, 39 seconds

Yeah. So um there are definitely pros and cons um to both approaches. I will I will stop you one second there. All this simulation is run on our production code

38:47

38 minutes, 47 seconds

if I didn't make that totally clear. So the processes huh in the production environment.

38:52

38 minutes, 52 seconds

Yes that's right. So the only part of our actual production code that's not tested under simulation is the part that actually does the non- simulated talking to disks and networks which we obviously

39:01

39 minutes, 1 second

can't simulate although we've thought about how we could. Um right so so right so the benefit of simulation is you can do many many more

39:09

39 minutes, 9 seconds

different types of things and you can generally be far more brutal and far more like calculatedly evil. Like in a

39:18

39 minutes, 18 seconds

real production environment, you don't have like omnipotent evil godlike power to like stop and start network connections in the most inconvenient

39:25

39 minutes, 25 seconds

possible way or to like do what you know is like the hard case for Paxos and like deliberately do that to try and screw

39:33

39 minutes, 33 seconds

with it, right? Um on the plus side, like doing it for real in your for real production environment maybe teaches you something about hardware that you didn't

39:40

39 minutes, 40 seconds

know, right? So sinkhole is hopefully I really hope not anything like what any of our customers run in production. Um

39:49

39 minutes, 49 seconds

maybe there's something wrong with all those discs and and network cards that our customers run in production that we don't know about. So there's advantages to both approaches. We should probably we could probably do a lot more of that.

39:59

39 minutes, 59 seconds

Yeah.

40:00

40 minutes

What do you think Hurst would think of the deal?

40:03

40 minutes, 3 seconds

Uh I mean Hurst was a statistician, not an environmentalist or a development economist, but I I don't I don't know.

40:12

40 minutes, 12 seconds

We got it.

40:13

40 minutes, 13 seconds

We're done. All right. Sorry. Uh I'll talk to you after. Thanks.

Sync to video time

All

From Strange Loop Conference

Related