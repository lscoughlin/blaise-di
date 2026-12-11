unit di.acceptance.tests;

interface

uses blaise.testing;

type
  TDIAcceptanceTests = class(TTestCase)
  published
    procedure TestLookupOrderQualifiersAndLists;
    procedure TestExposureAndFactoryLifetime;
    procedure TestSnapshotsAndEager;
    procedure TestObserverAndMissing;
    procedure TestFailureRetry;
    procedure TestObserverException;
    procedure TestInterfaceExposure;
    procedure TestFactoryObjectAndLifetime;
    procedure TestTypedClosure;
    procedure TestEagerDependencyAndObserverSnapshot;
    procedure TestEagerFailure;
    procedure TestRejectsMissingFactory;
  end;

implementation

uses
  SysUtils, Generics.Collections, blaise.di, blaise.di.observer;

type
  IProductFactory = interface
    function NewProduct(): TObject;
  end;
  TProductFactory = class(TObject, IProductFactory)
    function NewProduct(): TObject;
    destructor Destroy; override;
  end;
  IService = interface
    function Value(): Int;
  end;
  TService = class(TObject, IService)
    function Value(): Int;
  end;
  TClosureService = class
    Value: Int;
  end;
  TRepository = class end;
  TUsers = class(TRepository)
    Dependency: TRepository;
  end;
  TOrders = class(TRepository) end;
  TRaisingObserver = class(TObject, IContainerObserver)
    procedure OnEvent(const Event: TContainerEvent);
  end;
  TCountingObserver = class(TObject, IContainerObserver)
    Builds, Lookups, Starts, Finishes: Int;
    MissingLookups, FailedLookups, FailedBuilds, FailedInitializations,
      InvalidDurations: Int;
    procedure OnEvent(const Event: TContainerEvent);
  end;

var FactoryCalls, DependencyCalls, DestroyedFactories: Int;

function TProductFactory.NewProduct(): TObject;
begin Result := TObject.Create(); end;
destructor TProductFactory.Destroy;
begin Inc(DestroyedFactories); inherited Destroy(); end;

function TService.Value(): Int;
begin Result := 42; end;

procedure TRaisingObserver.OnEvent(const Event: TContainerEvent);
begin raise Exception.Create('observer'); end;

function MakeUsers(Container: TContainer): TUsers;
begin
  Inc(FactoryCalls);
  Result := TUsers.Create();
end;

function RetryUsers(Container: TContainer): TUsers;
begin
  Inc(FactoryCalls);
  if FactoryCalls = 1 then raise Exception.Create('first attempt');
  Result := TUsers.Create();
end;

function MakeDependency(Container: TContainer): TOrders;
begin
  Inc(DependencyCalls);
  Result := TOrders.Create();
end;

function MakeDependentUsers(Container: TContainer): TUsers;
begin
  Result := TUsers.Create();
  Result.Dependency := Container.InstanceOf<TOrders>();
end;

procedure TCountingObserver.OnEvent(const Event: TContainerEvent);
begin
  if (Event.Kind <> cekInitializationStarted) and (Event.ElapsedNs < 0) then
    Inc(InvalidDurations);
  if (Event.Kind = cekInstanceLookupCompleted) and (Event.Outcome = ceoMissing) then
    Inc(MissingLookups);
  if Event.Outcome = ceoFailed then
    case Event.Kind of
      cekInitializationCompleted: Inc(FailedInitializations);
      cekInstanceLookupCompleted, cekListLookupCompleted: Inc(FailedLookups);
      cekBuildCompleted: Inc(FailedBuilds);
    end;
  case Event.Kind of
    cekBuildCompleted: Inc(Builds);
    cekInstanceLookupCompleted, cekListLookupCompleted: Inc(Lookups);
    cekInitializationStarted: Inc(Starts);
    cekInitializationCompleted: Inc(Finishes);
  end;
end;

procedure TDIAcceptanceTests.TestLookupOrderQualifiersAndLists;
var B: TContainerBuilder; C: TContainer; First, Second, Audit: TRepository;
  L: TList<TRepository>;
begin
  First := TRepository.Create(); Second := TRepository.Create(); Audit := TRepository.Create();
  B := ContainerBuilder();
  B.RegisterInstance<TRepository>(First);
  B.RegisterInstance<TRepository>(Second);
  B.RegisterInstance<TRepository>(Audit, 'audit');
  C := B.Build();
  AssertTrue('first registration wins', C.InstanceOf<TRepository>() = First);
  AssertTrue('qualifier selects exact registration', C.InstanceOf<TRepository>('audit') = Audit);
  L := C.ListOf<TRepository>();
  AssertEquals('two unqualified registrations', 2, L.Count);
  AssertTrue('registration order', (L[0] = First) and (L[1] = Second));
  L.Clear();
  AssertEquals('list mutation does not change container', 2, C.ListOf<TRepository>().Count);
  AssertEquals('unknown qualifier is empty', 0, C.ListOf<TRepository>('missing').Count);
end;

procedure TDIAcceptanceTests.TestExposureAndFactoryLifetime;
var B: TContainerBuilder; C: TContainer; U: TUsers; Repos: TList<TRepository>; R: TRegistration<TUsers>;
begin
  FactoryCalls := 0;
  B := ContainerBuilder();
  R := B.RegisterFactory<TUsers>(@MakeUsers);
  R := R.Expose<TRepository>().Eager();
  C := B.Build();
  AssertEquals('eager exposure before lookup', 1, FactoryCalls);
  U := C.InstanceOf<TUsers>();
  Repos := C.ListOf<TRepository>();
  AssertEquals('one exposed repository', 1, Repos.Count);
  AssertTrue('alias preserves identity', Repos[0] = U);
  AssertEquals('one factory invocation', 1, FactoryCalls);
end;

procedure TDIAcceptanceTests.TestSnapshotsAndEager;
var B: TContainerBuilder; C1, C2: TContainer; R: TRegistration<TUsers>;
  Shared: TRepository;
begin
  FactoryCalls := 0;
  Shared := TRepository.Create();
  B := ContainerBuilder();
  B.RegisterInstance<TRepository>(Shared);
  R := B.RegisterFactory<TUsers>(@MakeUsers);
  R := R.Eager();
  R.Expose<TRepository>();
  C1 := B.Build();
  AssertEquals('eager build invokes factory', 1, FactoryCalls);
  B.RegisterInstance<TRepository>(TRepository.Create());
  C2 := B.Build();
  AssertEquals('second build invokes factory', 2, FactoryCalls);
  AssertTrue('supplied instance shared across builds', C1.InstanceOf<TRepository>() = C2.InstanceOf<TRepository>());
  AssertTrue('factory result is per container', C1.InstanceOf<TUsers>() <> C2.InstanceOf<TUsers>());
  AssertEquals('first snapshot unchanged', 2, C1.ListOf<TRepository>().Count);
  AssertEquals('second snapshot includes new registration', 3, C2.ListOf<TRepository>().Count);
end;

procedure TDIAcceptanceTests.TestObserverAndMissing;
var B: TContainerBuilder; C: TContainer; O: TCountingObserver; Missing: Boolean;
begin
  FactoryCalls := 0;
  O := TCountingObserver.Create();
  B := ContainerBuilder();
  B.WithObserver(O);
  B.RegisterFactory<TUsers>(@MakeUsers);
  C := B.Build();
  C.InstanceOf<TUsers>();
  C.InstanceOf<TUsers>();
  Missing := False;
  try
    C.InstanceOf<TOrders>('absent');
  except
    on E: EDIRegistrationMissing do Missing := True;
  end;
  AssertTrue('missing lookup raises', Missing);
  AssertEquals('one build event', 1, O.Builds);
  AssertEquals('cached and missing lookups reported', 3, O.Lookups);
  AssertEquals('only actual initialization starts', 1, O.Starts);
  AssertEquals('only actual initialization completes', 1, O.Finishes);
  AssertEquals('missing outcome reported', 1, O.MissingLookups);
  AssertEquals('completion durations nonnegative', 0, O.InvalidDurations);
end;

procedure TDIAcceptanceTests.TestFailureRetry;
var B: TContainerBuilder; C: TContainer; O: TCountingObserver; Failed: Boolean;
begin
  FactoryCalls := 0;
  O := TCountingObserver.Create();
  B := ContainerBuilder();
  B.WithObserver(O);
  B.RegisterFactory<TUsers>(@RetryUsers);
  C := B.Build();
  AssertEquals('lazy factory has not run', 0, FactoryCalls);
  Failed := False;
  try
    C.InstanceOf<TUsers>();
  except
    on E: Exception do Failed := True;
  end;
  AssertTrue('factory error propagated', Failed);
  AssertTrue('later lookup retries', C.InstanceOf<TUsers>() <> nil);
  AssertEquals('two attempts', 2, FactoryCalls);
  AssertEquals('two initialization starts', 2, O.Starts);
  AssertEquals('two initialization completions', 2, O.Finishes);
  AssertEquals('one failed attempt reported', 1, O.FailedInitializations);
  AssertEquals('one failed lookup reported', 1, O.FailedLookups);
end;

procedure TDIAcceptanceTests.TestObserverException;
var B: TContainerBuilder; C: TContainer; Item: TRepository;
begin
  Item := TRepository.Create();
  B := ContainerBuilder();
  B.WithObserver(TRaisingObserver.Create());
  B.RegisterInstance<TRepository>(Item);
  C := B.Build();
  AssertTrue('observer exception does not change lookup', C.InstanceOf<TRepository>() = Item);
end;

procedure TDIAcceptanceTests.TestInterfaceExposure;
var B: TContainerBuilder; C: TContainer; Service: TService;
  R: TRegistration<TService>; Face: IService;
begin
  Service := TService.Create();
  B := ContainerBuilder();
  R := B.RegisterInstance<TService>(Service);
  R.Expose<IService>();
  C := B.Build();
  Face := C.InstanceOf<IService>();
  AssertEquals('exposed interface dispatch', 42, Face.Value());
  AssertTrue('concrete identity retained', C.InstanceOf<TService>() = Service);
end;

procedure TDIAcceptanceTests.TestFactoryObjectAndLifetime;
var B: TContainerBuilder; C: TContainer; F: IProductFactory; A, D: TObject;
begin
  DestroyedFactories := 0;
  B := ContainerBuilder();
  B.RegisterInstance<IProductFactory>(TProductFactory.Create());
  C := B.Build();
  B := nil;
  F := C.InstanceOf<IProductFactory>();
  A := F.NewProduct(); D := F.NewProduct();
  AssertTrue('factory creates fresh products', (A <> nil) and (D <> nil) and (A <> D));
  AssertEquals('container retains supplied factory', 0, DestroyedFactories);
  C := nil;
  AssertEquals('lookup retains factory after container', 0, DestroyedFactories);
  F := nil;
  AssertEquals('factory released after final reference', 1, DestroyedFactories);
end;

procedure TDIAcceptanceTests.TestTypedClosure;
var B: TContainerBuilder; C: TContainer; F: TFactoryMethod<TClosureService>; N: Int;
begin
  N := 17;
  F := function(Container: TContainer): TClosureService
    begin Result := TClosureService.Create(); Result.Value := N; end;
  B := ContainerBuilder(); B.RegisterFactory<TClosureService>(F);
  C := B.Build();
  AssertEquals('captured closure value', 17, C.InstanceOf<TClosureService>().Value);
end;

procedure TDIAcceptanceTests.TestEagerDependencyAndObserverSnapshot;
var
  Builder: TContainerBuilder;
  First, Second: TContainer;
  EarlierObserver, LaterObserver: TCountingObserver;
begin
  DependencyCalls := 0;
  EarlierObserver := TCountingObserver.Create();
  LaterObserver := TCountingObserver.Create();
  Builder := ContainerBuilder();
  Builder.WithObserver(EarlierObserver);
  Builder.RegisterFactory<TOrders>(@MakeDependency);
  Builder.RegisterFactory<TUsers>(@MakeDependentUsers).Eager();
  First := Builder.Build();
  AssertEquals('eager factory initializes its lazy dependency', 1, DependencyCalls);
  AssertEquals('original observer sees both attempts', 2, EarlierObserver.Starts);

  Builder.WithObserver(LaterObserver);
  Second := Builder.Build();
  AssertTrue('injection and direct lookup share dependency',
    First.InstanceOf<TUsers>().Dependency = First.InstanceOf<TOrders>());
  AssertTrue('second container injects its own dependency',
    Second.InstanceOf<TUsers>().Dependency <> First.InstanceOf<TUsers>().Dependency);
  AssertEquals('earlier observer keeps its own build event', 1, EarlierObserver.Builds);
  AssertEquals('later observer gets the second build event', 1, LaterObserver.Builds);
  AssertEquals('earlier observer receives first-container calls', 4, EarlierObserver.Lookups);
  AssertEquals('later observer receives second-container calls', 2, LaterObserver.Lookups);
end;

procedure TDIAcceptanceTests.TestEagerFailure;
var
  Builder: TContainerBuilder;
  Observer: TCountingObserver;
  Failed: Boolean;
begin
  FactoryCalls := 0;
  Observer := TCountingObserver.Create();
  Builder := ContainerBuilder();
  Builder.WithObserver(Observer);
  Builder.RegisterFactory<TUsers>(@RetryUsers).Eager();
  Failed := False;
  try
    Builder.Build();
  except
    on E: Exception do Failed := E.Message = 'first attempt';
  end;
  AssertTrue('build propagates the factory exception', Failed);
  AssertEquals('failed build event reported', 1, Observer.FailedBuilds);
  AssertEquals('failed initialization reported', 1, Observer.FailedInitializations);
  AssertTrue('builder remains reusable after failure', Builder.Build() <> nil);
end;

procedure TDIAcceptanceTests.TestRejectsMissingFactory;
var
  Builder: TContainerBuilder;
  Factory: TFactoryMethod<TUsers>;
  Container: TContainer;
  Failed: Boolean;
begin
  Builder := ContainerBuilder();
  Factory := nil;
  Failed := False;
  try
    Builder.RegisterFactory<TUsers>(Factory);
  except
    on E: Exception do Failed := E.Message = 'A factory must be provided';
  end;
  AssertTrue('empty factory reference rejected', Failed);
  Container := Builder.Build();
  AssertEquals('no registration added', 0, Container.ListOf<TUsers>().Count);
end;

initialization
  RegisterTest(TDIAcceptanceTests);
end.
