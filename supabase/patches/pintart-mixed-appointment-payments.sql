-- Allow verified split receipts on completed appointments; all prior validation remains.
begin;
DO $patch$
DECLARE v text; old_text text; new_text text;
BEGIN
 v:=pg_get_functiondef('pintart_private.validate_payload(jsonb,jsonb)'::regprocedure);
 old_text:=$old$coalesce(r->>'paymentMethod','') not in ('Pix','Cartão','Dinheiro','Transferência','Cashback')$old$; new_text:=$new$coalesce(r->>'paymentMethod','') not in ('Pix','Cartão','Dinheiro','Transferência','Cashback','Misto')$new$;
 IF position(old_text in v)>0 THEN EXECUTE replace(v,old_text,new_text); ELSIF position(new_text in v)=0 THEN RAISE EXCEPTION 'Unexpected appointment validator; migration stopped'; END IF;
 v:=pg_get_functiondef('pintart_private.validate_fixed_finance(jsonb,jsonb)'::regprocedure);
 old_text:=$old$array['appointmentId','purchaseId','pixAdvanceFor','pixRefundFor','financeAdjustment','relatedEntryId'] then raise exception 'Pagamento misto permitido em lançamentos manuais, não em operações vinculadas.'$old$; new_text:=$new$array['purchaseId','pixAdvanceFor','pixRefundFor','financeAdjustment','relatedEntryId'] then raise exception 'Pagamento misto permitido em lançamentos manuais e conclusão de atendimento, não nesta operação vinculada.'$new$;
 IF position(old_text in v)>0 THEN EXECUTE replace(v,old_text,new_text); ELSIF position(new_text in v)=0 THEN RAISE EXCEPTION 'Unexpected finance validator; migration stopped'; END IF;
END $patch$;
ALTER TABLE pintart_core.appointments DROP CONSTRAINT appointments_payment_method_check;
ALTER TABLE pintart_core.appointments ADD CONSTRAINT appointments_payment_method_check CHECK(payment_method IN ('Pix','Cartão','Dinheiro','Transferência','Cashback','Misto'));
COMMIT;
