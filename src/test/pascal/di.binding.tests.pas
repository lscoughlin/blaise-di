unit di.binding.tests;

interface

uses blaise.testing;

type
  TDIBindingTests = class(TTestCase)
  published
    procedure TestBindingsAndSnapshots;
    procedure TestObserverAndMissing;
    procedure TestRetainedLifetime;
    procedure TestFactoryLifetime;
    procedure TestFactoryParameterForwarding;
  end;

implementation

uses SysUtils, Generics.Collections, blaise.di, blaise.di.observer;

type
  IProbe = interface
    function Number(): Int;
  end;
  TBaseProbe = class end;
  TProbe = class(TBaseProbe, IProbe)
    function Number(): Int;
  end;
  TTracked = class
    destructor Destroy; override;
  end;
  TRecordingObserver = class(IContainerObserver)
    Count: Int;
    Last: TContainerEvent;
    Fail: Boolean;
    procedure OnEvent(const Event: TContainerEvent);
  end;

var Destroyed: Int;

destructor TTracked.Destroy;
begin
  Destroyed := Destroyed + 1;
  inherited Destroy();
end;

function CreateTracked(Container: TContainer): TTracked;
begin Result := TTracked.Create(); end;

procedure ForwardFactory(Builder: TContainerBuilder;
  const Factory: TFactoryMethod<TTracked>);
begin
  Builder.RegisterFactory<TTracked>(Factory);
end;

function TProbe.Number(): Int;
begin Result := 17; end;

procedure TRecordingObserver.OnEvent(const Event: TContainerEvent);
begin
  Count := Count + 1;
  Last := Event;
  if Fail then raise Exception.Create('observer');
end;

procedure TDIBindingTests.TestBindingsAndSnapshots;
var Builder: TContainerBuilder; C1, C2: TContainer;
  One, Two: TProbe; Reg: TRegistration<TProbe>;
  List: TList<TProbe>; Base: TBaseProbe; Intf: IProbe;
begin
  Builder := ContainerBuilder();
  One := TProbe.Create(); Two := TProbe.Create();
  Reg := Builder.RegisterInstance<TProbe>(One);
  Reg.Expose<TBaseProbe>();
  Reg.Expose<TBaseProbe>();
  Reg.Expose<IProbe>();
  C1 := Builder.Build();
  Builder.RegisterInstance<TProbe>(Two);
  Builder.RegisterInstance<TProbe>(Two, 'named');
  C2 := Builder.Build();
  AssertTrue('concrete identity', C1.InstanceOf<TProbe>() = One);
  AssertEquals('duplicate exposure ignored', 1, C1.ListOf<TBaseProbe>().Count);
  Base := C1.InstanceOf<TBaseProbe>();
  AssertTrue('base identity', Base = One);
  Intf := C1.InstanceOf<IProbe>();
  AssertEquals('interface dispatch', 17, Intf.Number());
  List := C1.ListOf<TProbe>();
  AssertEquals('snapshot length', 1, List.Count);
  List.Clear();
  AssertEquals('fresh list', 1, C1.ListOf<TProbe>().Count);
  List := C2.ListOf<TProbe>();
  AssertEquals('registration count', 2, List.Count);
  AssertTrue('registration order', (List[0] = One) and (List[1] = Two));
  AssertTrue('first match', C2.InstanceOf<TProbe>() = One);
  AssertTrue('qualified match', C2.InstanceOf<TProbe>('named') = Two);
  AssertEquals('empty list', 0, C2.ListOf<TProbe>('absent').Count);
end;

procedure TDIBindingTests.TestObserverAndMissing;
var Builder: TContainerBuilder; C: TContainer; Observer: TRecordingObserver;
  Probe: TProbe; Missing: Boolean;
begin
  Builder := ContainerBuilder();
  Observer := TRecordingObserver.Create();
  Builder.WithObserver(Observer);
  Probe := TProbe.Create();
  Builder.RegisterInstance<TProbe>(Probe);
  C := Builder.Build();
  AssertEquals('build event', 1, Observer.Count);
  AssertTrue('build kind', Observer.Last.Kind = cekBuildCompleted);
  AssertTrue('build outcome', Observer.Last.Outcome = ceoSucceeded);
  AssertTrue('lookup result', C.InstanceOf<TProbe>() = Probe);
  AssertTrue('lookup kind', Observer.Last.Kind = cekInstanceLookupCompleted);
  AssertTrue('lookup outcome', Observer.Last.Outcome = ceoSucceeded);
  AssertEquals('qualified lookup type name', 'di.binding.tests.TProbe', Observer.Last.TypeName);
  AssertTrue('elapsed nonnegative', Observer.Last.ElapsedNs >= 0);
  Missing := False;
  try
    C.InstanceOf<TProbe>('absent');
  except
    on E: EDIRegistrationMissing do
    begin
      Missing := True;
      AssertTrue('name in error', Pos('TProbe', E.Message) > 0);
      AssertTrue('qualifier in error', Pos('absent', E.Message) > 0);
    end;
  end;
  AssertTrue('missing raised', Missing);
  AssertTrue('missing outcome', Observer.Last.Outcome = ceoMissing);
  Observer.Fail := True;
  AssertTrue('observer exception ignored', C.InstanceOf<TProbe>() = Probe);
end;

procedure TDIBindingTests.TestRetainedLifetime;
var Builder: TContainerBuilder; C: TContainer; Item, Found: TTracked;
  Reg: TRegistration<TTracked>;
begin
  Destroyed := 0;
  Builder := ContainerBuilder();
  Item := TTracked.Create();
  Reg := Builder.RegisterInstance<TTracked>(Item);
  C := Builder.Build();
  Item := nil;
  Reg := nil;
  Builder := nil;
  AssertEquals('container retains supplied object', 0, Destroyed);
  Found := C.InstanceOf<TTracked>();
  C := nil;
  AssertEquals('lookup retains supplied object', 0, Destroyed);
  Found := nil;
  AssertEquals('last reference releases supplied object', 1, Destroyed);
end;

procedure TDIBindingTests.TestFactoryLifetime;
var Builder: TContainerBuilder; C: TContainer; Found: TTracked;
  Factory: TFactoryMethod<TTracked>;
begin
  Destroyed := 0;
  Builder := ContainerBuilder();
  Factory := @CreateTracked;
  Builder.RegisterFactory<TTracked>(Factory);
  C := Builder.Build();
  AssertEquals('lazy', 0, Destroyed);
  Found := C.InstanceOf<TTracked>();
  Builder := nil;
  C := nil;
  AssertEquals('caller retains result', 0, Destroyed);
  Found := nil;
  AssertEquals('last reference releases result', 1, Destroyed);
end;

procedure TDIBindingTests.TestFactoryParameterForwarding;
var Builder: TContainerBuilder; C: TContainer; Found: TTracked;
  Factory: TFactoryMethod<TTracked>;
begin
  Builder := ContainerBuilder();
  Factory := @CreateTracked;
  ForwardFactory(Builder, Factory);
  C := Builder.Build();
  Found := C.InstanceOf<TTracked>();
  AssertTrue('factory forwarded from identically named parameter', Found <> nil);
end;

initialization
  RegisterTest(TDIBindingTests);
end.
