unit di.resolver.tests;
interface
uses blaise.testing;
type
  TDIResolverTests = class(TTestCase)
  protected
    procedure TearDown; override;
  published
    procedure TestCachedAndRetry;
    procedure TestDirectAndIndirectCycle;
    procedure TestFibreWaitersAndIndependentWork;
    procedure TestFibreFailureAndRetry;
    procedure TestCrossContextCycle;
    procedure TestCrossThreadCycle;
    procedure TestCancellationOfWaitingOwner;
    procedure TestThreadWaiters;
    procedure TestOwnerCancellationBroadcast;
    procedure TestNonExceptionFailure;
    procedure TestIndependentThreads;
  end;
implementation
uses SysUtils, async.sync, async.fibers, async.errors, async.thread, blaise.di.resolver, blaise.di.observer;
var R: TDIResolver; Calls: Int; Gate: TFiberEvent; First, Second: TObject;
    ReadyA, ReadyB: TFiberEvent; Failures, Cancelled: Int;
    CycleSeenA, CycleSeenB: Boolean;
    WaiterTask: TFiberTask; ThreadReady: TFiberEvent; RawFailure: TObject;
procedure TDIResolverTests.TearDown;
begin
  WaiterTask := nil;
  if SchedulerLiveCount() = 0 then ResetScheduler();
  R := nil;
  Gate := nil;
  ReadyA := nil;
  ReadyB := nil;
  ThreadReady := nil;
  First := nil;
  Second := nil;
  RawFailure := nil;
end;
function Once(C: TObject): TObject;
begin
  Calls := Calls + 1;
  Result := TObject.Create();
end;
function FailOnce(C: TObject): TObject;
begin
  Calls := Calls + 1;
  if Calls = 1 then raise Exception.Create('first failure');
  Result := TObject.Create();
end;
function Direct(C: TObject): TObject;
begin Result := R.Resolve(0, 'A', '', @Direct, nil); end;
function CycleA(C: TObject): TObject;
begin Result := R.Resolve(1, 'B', '', @CycleB, nil); end;
function CycleB(C: TObject): TObject;
begin Result := R.Resolve(0, 'A', '', @CycleA, nil); end;
function Slow(C: TObject): TObject;
begin
  Calls := Calls + 1;
  Gate.Wait();
  Result := TObject.Create();
end;
procedure FiberOne(P: Pointer);
begin First := R.Resolve(0, 'slow', '', @Slow, nil); end;
procedure FiberTwo(P: Pointer);
begin Second := R.Resolve(0, 'slow', '', @Slow, nil); end;
procedure FiberIndependent(P: Pointer);
var V: TObject;
begin
  V := R.Resolve(1, 'independent', '', @Once, nil);
  Gate.Signal();
end;
function FailureSlow(C: TObject): TObject;
begin
  Calls := Calls + 1;
  if Calls = 1 then
  begin
    Gate.Wait();
    raise Exception.Create('shared failure');
  end;
  Result := TObject.Create();
end;
procedure FailureCaller(P: Pointer);
begin
  try R.Resolve(0, 'failure', '', @FailureSlow, nil);
  except on E: Exception do if E.Message = 'shared failure' then Failures := Failures + 1; end;
end;
procedure ReleaseGate(P: Pointer);
begin Gate.Signal(); end;
function CrossA(C: TObject): TObject;
begin
  ReadyA.Signal(); ReadyB.Wait();
  Result := R.Resolve(1, 'B', '', @CrossB, nil);
end;
function CrossB(C: TObject): TObject;
begin
  ReadyB.Signal(); ReadyA.Wait();
  Result := R.Resolve(0, 'A', '', @CrossA, nil);
end;
procedure CrossCallerA(P: Pointer);
begin
  try R.Resolve(0, 'A', '', @CrossA, nil);
  except
    on E: EDIDependencyCycle do CycleSeenA :=
      (Pos('A -> B -> A', E.Message) > 0) or (Pos('B -> A -> B', E.Message) > 0);
  end;
end;
procedure CrossCallerB(P: Pointer);
begin
  try R.Resolve(1, 'B', '', @CrossB, nil);
  except
    on E: EDIDependencyCycle do CycleSeenB :=
      (Pos('A -> B -> A', E.Message) > 0) or (Pos('B -> A -> B', E.Message) > 0);
  end;
end;
function NestedSlow(C: TObject): TObject;
begin Result := R.Resolve(0, 'slow', '', @Slow, nil); end;
procedure NestedCaller(P: Pointer);
begin
  try R.Resolve(1, 'nested', '', @NestedSlow, nil);
  except on E: EFiberCancelled do Cancelled := Cancelled + 1; end;
end;
procedure CancelAndRelease(P: Pointer);
begin
  FiberCancel(WaiterTask);
  Gate.Signal();
end;
function ThreadSlow(C: TObject): TObject;
begin
  Calls := Calls + 1;
  ReadyA.Signal(); Gate.Wait();
  Result := TObject.Create();
end;
procedure ThreadFirst(P: Pointer);
begin First := R.Resolve(0, 'slow', '', @ThreadSlow, nil); end;
procedure ThreadSecond(P: Pointer);
begin
  ThreadReady.Signal();
  Second := R.Resolve(0, 'slow', '', @ThreadSlow, nil);
end;
function RawSlow(C: TObject): TObject;
begin
  Calls := Calls + 1;
  if Calls = 1 then begin Gate.Wait(); raise RawFailure; end;
  Result := TObject.Create();
end;
procedure RawCaller(P: Pointer);
begin
  try R.Resolve(0, 'raw', '', @RawSlow, nil);
  except on E: TObject do if E = RawFailure then Failures := Failures + 1; end;
end;
procedure CancelOwner(P: Pointer);
begin FiberCancel(WaiterTask); end;
procedure CancelCaller(P: Pointer);
begin
  try R.Resolve(0, 'slow', '', @Slow, nil);
  except on E: EFiberCancelled do Cancelled := Cancelled + 1; end;
end;
function IndependentWork(C: TObject): TObject;
begin Gate.Signal(); Result := TObject.Create(); end;
procedure ThreadIndependent(P: Pointer);
begin Second := R.Resolve(1, 'other', '', @IndependentWork, nil); end;
procedure TDIResolverTests.TestCachedAndRetry;
var A, B: TObject; Raised: Boolean;
begin
  Calls := 0; R := TDIResolver.Create(1, nil);
  A := R.Resolve(0, 'A', '', @Once, nil);
  B := R.Resolve(0, 'A', '', @Once, nil);
  AssertTrue('same singleton', A = B);
  AssertEquals('one attempt', 1, Calls);
  Calls := 0; R := TDIResolver.Create(1, nil); Raised := False;
  try R.Resolve(0, 'A', '', @FailOnce, nil); except on E: Exception do Raised := E.Message = 'first failure'; end;
  AssertTrue('first failure', Raised);
  A := R.Resolve(0, 'A', '', @FailOnce, nil);
  AssertTrue('retry succeeds', A <> nil);
  AssertEquals('two attempts', 2, Calls);
end;
procedure TDIResolverTests.TestDirectAndIndirectCycle;
var Raised: Boolean;
begin
  R := TDIResolver.Create(2, nil); Raised := False;
  try R.Resolve(0, 'A', '', @Direct, nil); except on E: EDIDependencyCycle do Raised := Pos('A -> A', E.Message) > 0; end;
  AssertTrue('direct cycle chain', Raised);
  Raised := False;
  try R.Resolve(0, 'A', '', @CycleA, nil); except on E: EDIDependencyCycle do Raised := Pos('B -> A -> B', E.Message) > 0; end;
  AssertTrue('indirect cycle chain', Raised);
end;
procedure TDIResolverTests.TestFibreWaitersAndIndependentWork;
begin
  R := TDIResolver.Create(2, nil); Calls := 0; First := nil; Second := nil;
  Gate := TFiberEvent.Create(False);
  SpawnFiber(@FiberOne, nil); SpawnFiber(@FiberTwo, nil); SpawnFiber(@FiberIndependent, nil);
  RunScheduler();
  AssertTrue('both receive same instance', (First <> nil) and (First = Second));
  AssertEquals('one slow and one independent', 2, Calls);
end;
procedure TDIResolverTests.TestFibreFailureAndRetry;
var V: TObject;
begin
  R := TDIResolver.Create(1, nil); Calls := 0; Failures := 0;
  Gate := TFiberEvent.Create(False);
  SpawnFiber(@FailureCaller, nil); SpawnFiber(@FailureCaller, nil); SpawnFiber(@ReleaseGate, nil);
  RunScheduler();
  AssertEquals('both callers receive failure', 2, Failures);
  AssertEquals('one failed attempt', 1, Calls);
  V := R.Resolve(0, 'failure', '', @FailureSlow, nil);
  AssertTrue('later retry succeeds', V <> nil);
  AssertEquals('two attempts', 2, Calls);
end;
procedure TDIResolverTests.TestCrossContextCycle;
begin
  R := TDIResolver.Create(2, nil);
  CycleSeenA := False;
  CycleSeenB := False;
  ReadyA := TFiberEvent.Create(False); ReadyB := TFiberEvent.Create(False);
  SpawnFiber(@CrossCallerA, nil); SpawnFiber(@CrossCallerB, nil);
  RunScheduler();
  AssertTrue('both fibres receive the cycle chain', CycleSeenA and CycleSeenB);
end;

procedure TDIResolverTests.TestCrossThreadCycle;
var
  A, B: IThread;
begin
  R := TDIResolver.Create(2, nil);
  CycleSeenA := False;
  CycleSeenB := False;
  ReadyA := TFiberEvent.Create(False);
  ReadyB := TFiberEvent.Create(False);
  A := NewDedicatedThread(@CrossCallerA, nil);
  B := NewDedicatedThread(@CrossCallerB, nil);
  A.Start();
  B.Start();
  A.WaitFor();
  B.WaitFor();
  AssertTrue('both threads receive the cycle chain', CycleSeenA and CycleSeenB);
end;
procedure TDIResolverTests.TestCancellationOfWaitingOwner;
var V: TObject;
begin
  R := TDIResolver.Create(2, nil); Calls := 0; Cancelled := 0; First := nil;
  Gate := TFiberEvent.Create(False);
  SpawnFiber(@FiberOne, nil);
  WaiterTask := SpawnFiber(@NestedCaller, nil);
  SpawnFiber(@CancelAndRelease, nil);
  RunScheduler();
  AssertEquals('waiting owner cancelled', 1, Cancelled);
  AssertTrue('underlying attempt succeeds', First <> nil);
  V := R.Resolve(1, 'nested', '', @NestedSlow, nil);
  AssertTrue('cancelled owner can retry', V = First);
end;
procedure TDIResolverTests.TestThreadWaiters;
var A, B: IThread;
begin
  R := TDIResolver.Create(1, nil); Calls := 0; First := nil; Second := nil;
  ReadyA := TFiberEvent.Create(False); ThreadReady := TFiberEvent.Create(False);
  Gate := TFiberEvent.Create(False);
  A := NewDedicatedThread(@ThreadFirst, nil); B := NewDedicatedThread(@ThreadSecond, nil);
  A.Start(); ReadyA.Wait(); B.Start(); ThreadReady.Wait(); Gate.Signal();
  A.WaitFor(); B.WaitFor();
  AssertTrue('thread callers share singleton', (First <> nil) and (First = Second));
  AssertEquals('one attempt', 1, Calls);
end;
procedure TDIResolverTests.TestOwnerCancellationBroadcast;
var V: TObject;
begin
  R := TDIResolver.Create(1, nil); Calls := 0; Cancelled := 0;
  Gate := TFiberEvent.Create(False);
  WaiterTask := SpawnFiber(@CancelCaller, nil);
  SpawnFiber(@CancelCaller, nil); SpawnFiber(@CancelOwner, nil);
  RunScheduler();
  AssertEquals('owner and waiter receive cancellation', 2, Cancelled);
  AssertEquals('one cancelled attempt', 1, Calls);
  Gate.Signal(); V := R.Resolve(0, 'slow', '', @Slow, nil);
  AssertTrue('cancelled attempt retries', V <> nil);
end;
procedure TDIResolverTests.TestNonExceptionFailure;
var V: TObject;
begin
  R := TDIResolver.Create(1, nil); Calls := 0; Failures := 0;
  Gate := TFiberEvent.Create(False); RawFailure := TObject.Create();
  SpawnFiber(@RawCaller, nil); SpawnFiber(@RawCaller, nil); SpawnFiber(@ReleaseGate, nil);
  RunScheduler();
  AssertEquals('both callers receive raw object', 2, Failures);
  AssertEquals('one raw failure attempt', 1, Calls);
  V := R.Resolve(0, 'raw', '', @RawSlow, nil);
  AssertTrue('raw failure retries', V <> nil);
end;
procedure TDIResolverTests.TestIndependentThreads;
var A, B: IThread;
begin
  R := TDIResolver.Create(2, nil); Calls := 0; First := nil; Second := nil;
  ReadyA := TFiberEvent.Create(False); Gate := TFiberEvent.Create(False);
  A := NewDedicatedThread(@ThreadFirst, nil); B := NewDedicatedThread(@ThreadIndependent, nil);
  A.Start(); ReadyA.Wait(); B.Start(); A.WaitFor(); B.WaitFor();
  AssertTrue('independent factory releases first', (First <> nil) and (Second <> nil));
end;
initialization
  RegisterTest(TDIResolverTests);
end.
