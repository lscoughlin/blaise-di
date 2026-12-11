unit blaise.di.resolver;

interface

uses
  SysUtils, async.sync, blaise.di.observer;

type
  TDIInitializer = reference to function(Context: TObject): TObject;

  TDIAttempt = class
  public
    Done: TFiberEvent;
    Value: TObject;
    Failure: TObject;
    WaitingFor: TDIAttempt;
    LabelText: string;
    constructor Create(const ALabel: string);
  end;

  TDIResolver = class
  private
    FAttempts: array of TDIAttempt;
    FObserver: IContainerObserver;
  public
    constructor Create(RegistrationCount: Int; const Observer: IContainerObserver);
    function Resolve(RegistrationId: Int; const DeclaredType, Qualifier: string;
      const Initialize: TDIInitializer; Context: TObject): TObject;
  end;

implementation

uses runtime.thread;

var
  GraphLock: array[0..7] of Int64;
threadvar
  CurrentAttempt: TDIAttempt;

constructor TDIAttempt.Create(const ALabel: string);
begin
  inherited Create();
  Done := TFiberEvent.Create(False);
  LabelText := ALabel;
end;

constructor TDIResolver.Create(RegistrationCount: Int;
  const Observer: IContainerObserver);
begin
  inherited Create();
  SetLength(FAttempts, RegistrationCount);
  FObserver := Observer;
end;

function TDIResolver.Resolve(RegistrationId: Int;
  const DeclaredType, Qualifier: string; const Initialize: TDIInitializer;
  Context: TObject): TObject;
var
  Attempt, Parent, Walk: TDIAttempt;
  Owner: Boolean;
  Chain, LabelText: string;
  Started: Int64;
begin
  if (RegistrationId < 0) or (RegistrationId >= Length(FAttempts)) then
    raise EDIResolutionError.Create('Invalid registration ID');
  Parent := CurrentAttempt;
  Owner := False;
  pthread_mutex_lock(@GraphLock[0]);
  try
    Attempt := FAttempts[RegistrationId];
    if Attempt = nil then
    begin
      LabelText := DeclaredType;
      if Qualifier <> '' then LabelText := LabelText + '[' + Qualifier + ']';
      Attempt := TDIAttempt.Create(LabelText);
      FAttempts[RegistrationId] := Attempt;
      Owner := True;
    end;
    if Parent <> nil then
    begin
      Walk := Attempt;
      while Walk <> nil do
      begin
        if Walk = Parent then
        begin
          Chain := Parent.LabelText;
          Walk := Attempt;
          while Walk <> Parent do
          begin
            Chain := Chain + ' -> ' + Walk.LabelText;
            Walk := Walk.WaitingFor;
          end;
          Chain := Chain + ' -> ' + Parent.LabelText;
          raise EDIDependencyCycle.Create('Dependency cycle: ' + Chain);
        end;
        Walk := Walk.WaitingFor;
      end;
      Parent.WaitingFor := Attempt;
    end;
  finally
    pthread_mutex_unlock(@GraphLock[0]);
  end;
  try
    if Owner then
    begin
      CurrentAttempt := Attempt;
      Started := DIObserverClock(FObserver);
      DIReport(FObserver, cekInitializationStarted, ceoPending, DeclaredType, Qualifier, Started);
      try
        try
          Attempt.Value := Initialize(Context);
        except
          on E: TObject do
          begin
            pthread_mutex_lock(@GraphLock[0]);
            try
              Attempt.Failure := E;
              FAttempts[RegistrationId] := nil;
            finally
              pthread_mutex_unlock(@GraphLock[0]);
            end;
            Attempt.Done.Signal();
            DIReport(FObserver, cekInitializationCompleted, ceoFailed, DeclaredType, Qualifier, Started);
            raise;
          end;
        end;
        Attempt.Done.Signal();
        DIReport(FObserver, cekInitializationCompleted, ceoSucceeded, DeclaredType, Qualifier, Started);
      finally
        CurrentAttempt := Parent;
      end;
    end
    else
      Attempt.Done.Wait();
    if Attempt.Failure <> nil then raise Attempt.Failure;
    Result := Attempt.Value;
  finally
    if Parent <> nil then
    begin
      pthread_mutex_lock(@GraphLock[0]);
      try
        Parent.WaitingFor := nil;
      finally
        pthread_mutex_unlock(@GraphLock[0]);
      end;
    end;
  end;
end;

initialization
  pthread_mutex_init(@GraphLock[0], nil);
finalization
  pthread_mutex_destroy(@GraphLock[0]);
end.
