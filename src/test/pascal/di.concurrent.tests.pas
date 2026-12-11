unit di.concurrent.tests;
interface
uses blaise.testing;
type
  TDIConcurrentTests = class(TTestCase)
  protected
    procedure TearDown; override;
  published
    procedure TestFibreAliasWaiters;
    procedure TestFibreFailureWaiterRetry;
    procedure TestThreadAliasWaiters;
    procedure TestObserverDoesNotHoldResolverLock;
  end;
implementation
uses SysUtils, async.sync, async.fibers, async.thread, blaise.di, blaise.di.observer;
type
  TBase = class end;
  TService = class(TBase) end;
  TOther = class end;
  TObserver = class(TObject, IContainerObserver)
    Starts, Finishes: Int;
    Block: Boolean;
    procedure OnEvent(const Event: TContainerEvent);
  end;
var C: TContainer; Gate, Ready, WaiterReady: TFiberEvent; Calls, Failures: Int;
  First: TService; Second: TBase; Other: TOther; O: TObserver;

procedure TObserver.OnEvent(const Event: TContainerEvent);
begin
  if Event.Kind = cekInitializationStarted then
  begin
    Inc(Starts);
    if Block then begin Block := False; Ready.Signal(); Gate.Wait(); end;
  end;
  if Event.Kind = cekInitializationCompleted then Inc(Finishes);
end;
function Slow(Container: TContainer): TService;
begin Inc(Calls); Ready.Signal(); Gate.Wait(); Result := TService.Create(); end;
function FailSlow(Container: TContainer): TService;
begin
  Inc(Calls);
  if Calls = 1 then begin Ready.Signal(); Gate.Wait(); raise Exception.Create('attempt failed'); end;
  Result := TService.Create();
end;
function MakeOther(Container: TContainer): TOther;
begin Result := TOther.Create(); end;
procedure Single(P: Pointer);
begin First := C.InstanceOf<TService>(); end;
procedure AliasList(P: Pointer);
begin
  WaiterReady.Signal();
  Second := C.ListOf<TBase>()[0];
end;
procedure Release(P: Pointer);
begin WaiterReady.Wait(); FiberYield(); Gate.Signal(); end;
procedure FailSingle(P: Pointer);
begin
  try C.InstanceOf<TService>();
  except on E: Exception do if E.Message = 'attempt failed' then Inc(Failures); end;
end;
procedure FailList(P: Pointer);
begin
  WaiterReady.Signal();
  try C.ListOf<TBase>();
  except on E: Exception do if E.Message = 'attempt failed' then Inc(Failures); end;
end;
procedure Independent(P: Pointer);
begin Other := C.InstanceOf<TOther>(); Gate.Signal(); end;
procedure PrepareCase(Fail: Boolean; Observer: TObserver);
var B: TContainerBuilder; R: TRegistration<TService>;
begin
  Calls := 0; Failures := 0; First := nil; Second := nil; Other := nil;
  Gate := TFiberEvent.Create(False); Ready := TFiberEvent.Create(False);
  WaiterReady := TFiberEvent.Create(False);
  B := ContainerBuilder(); B.WithObserver(Observer);
  if Fail then R := B.RegisterFactory<TService>(@FailSlow)
  else R := B.RegisterFactory<TService>(@Slow);
  R.Expose<TBase>();
  B.RegisterFactory<TOther>(@MakeOther);
  C := B.Build();
end;
procedure TDIConcurrentTests.TearDown;
begin
  ResetScheduler();
  C := nil; O := nil; Gate := nil; Ready := nil; WaiterReady := nil;
  First := nil; Second := nil; Other := nil;
  inherited TearDown();
end;
procedure TDIConcurrentTests.TestFibreAliasWaiters;
begin
  O := TObserver.Create(); PrepareCase(False, O);
  SpawnFiber(@Single, nil); SpawnFiber(@AliasList, nil); SpawnFiber(@Release, nil);
  RunScheduler();
  AssertTrue('same singleton through alias list', (First <> nil) and (First = Second));
  AssertEquals('one attempt', 1, Calls);
  AssertEquals('one initialization start', 1, O.Starts);
  AssertEquals('one initialization completion', 1, O.Finishes);
end;
procedure TDIConcurrentTests.TestFibreFailureWaiterRetry;
begin
  O := TObserver.Create(); PrepareCase(True, O);
  SpawnFiber(@FailSingle, nil); SpawnFiber(@FailList, nil); SpawnFiber(@Release, nil);
  RunScheduler();
  AssertEquals('owner and waiting alias receive failure', 2, Failures);
  AssertEquals('one failed attempt', 1, Calls);
  First := C.InstanceOf<TService>();
  AssertTrue('later retry succeeds', First <> nil);
  AssertEquals('two attempts', 2, Calls);
  AssertEquals('two initialization starts', 2, O.Starts);
  AssertEquals('two initialization completions', 2, O.Finishes);
end;
procedure TDIConcurrentTests.TestThreadAliasWaiters;
var A, B: IThread;
begin
  O := TObserver.Create(); PrepareCase(False, O);
  A := NewDedicatedThread(@Single, nil); B := NewDedicatedThread(@AliasList, nil);
  A.Start(); Ready.Wait(); B.Start(); WaiterReady.Wait(); Gate.Signal();
  A.WaitFor(); B.WaitFor();
  AssertTrue('thread alias shares singleton', (First <> nil) and (First = Second));
  AssertEquals('one attempt', 1, Calls);
  AssertEquals('one initialization start', 1, O.Starts);
  AssertEquals('one initialization completion', 1, O.Finishes);
end;
procedure TDIConcurrentTests.TestObserverDoesNotHoldResolverLock;
begin
  O := TObserver.Create(); PrepareCase(False, O); O.Block := True;
  SpawnFiber(@Single, nil); SpawnFiber(@Independent, nil);
  RunScheduler();
  AssertTrue('independent lookup completes while callback waits', Other <> nil);
  AssertTrue('original lookup completes', First <> nil);
end;
initialization RegisterTest(TDIConcurrentTests);
end.
