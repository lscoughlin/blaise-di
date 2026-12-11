unit blaise.di.observer;

interface

uses
  SysUtils;

type
  EDIResolutionError = class(Exception);
  EDIRegistrationMissing = class(EDIResolutionError);
  EDIDependencyCycle = class(EDIResolutionError);

  TContainerEventKind = (cekBuildCompleted, cekInstanceLookupCompleted,
    cekListLookupCompleted, cekInitializationStarted, cekInitializationCompleted);
  TContainerEventOutcome = (ceoPending, ceoSucceeded, ceoMissing, ceoFailed);

  TContainerEvent = record
    Kind: TContainerEventKind;
    Outcome: TContainerEventOutcome;
    TypeName: string;
    Qualifier: string;
    ElapsedNs: Int64;
  end;

  IContainerObserver = interface
    procedure OnEvent(const Event: TContainerEvent);
  end;

function DIObserverClock(const Observer: IContainerObserver): Int64;
procedure DIReport(const Observer: IContainerObserver; Kind: TContainerEventKind;
  Outcome: TContainerEventOutcome; const ATypeName, AQualifier: string;
  StartedAt: Int64);

implementation

uses async.fibers;

function DIObserverClock(const Observer: IContainerObserver): Int64;
begin
  Result := 0;
  if Observer <> nil then Result := MonotonicNowNs();
end;

procedure DIReport(const Observer: IContainerObserver; Kind: TContainerEventKind;
  Outcome: TContainerEventOutcome; const ATypeName, AQualifier: string;
  StartedAt: Int64);
var Event: TContainerEvent;
begin
  if Observer = nil then Exit;
  Event.Kind := Kind;
  Event.Outcome := Outcome;
  Event.TypeName := ATypeName;
  Event.Qualifier := AQualifier;
  Event.ElapsedNs := 0;
  if (StartedAt <> 0) and (Kind <> cekInitializationStarted) then
    Event.ElapsedNs := MonotonicNowNs() - StartedAt;
  try
    Observer.OnEvent(Event);
  except
  end;
end;

end.
