const axios = require('axios');
const logger = require('../utils/logger');

const PLANAPI_BASE_URL = process.env.PLANAPI_BASE_URL || 'https://planapi.in/api';
const PLANAPI_MEMBER_ID = process.env.PLANAPI_MEMBER_ID || '7315';
const PLANAPI_PASSWORD = process.env.PLANAPI_PASSWORD || 'A1recharge';

/**
 * Service to proxy requests to PlanAPI
 * Ensures PlanAPI only sees the backend's IP and credentials are kept secure.
 */
class PlanApiService {

  async _makeRequest(url) {
    // Explicitly define headers to ensure NO client IP forwarding happens
    const headers = {
      'Accept': 'application/json, text/plain, */*',
      'User-Agent': 'A1Recharge-Backend/1.0',
      'Connection': 'keep-alive'
    };

    try {
      const response = await axios.get(url, { headers });
      return response.data;
    } catch (error) {
      const status = error.response?.status ? `HTTP ${error.response.status}` : error.message;
      logger.warn('Plans', `Upstream PlanAPI request failed (${status})`);
      throw error;
    }
  }
  
  async detectMobileOperator(mobile) {
    const url = `${PLANAPI_BASE_URL}/Mobile/OperatorFetchNew?ApiUserID=${PLANAPI_MEMBER_ID}&ApiPassword=${PLANAPI_PASSWORD}&Mobileno=${mobile}`;
    const data = await this._makeRequest(url);
    const isError = (data.ERROR !== '0' && data.ERROR !== undefined) || data.STATUS === '0' || data.status === '0' || data.status === false;
    return { success: !isError, data };
  }

  async fetchMobilePlans(operatorCode, circleCode) {
    const url = `${PLANAPI_BASE_URL}/Mobile/NewMobilePlans?apimember_id=${PLANAPI_MEMBER_ID}&api_password=${PLANAPI_PASSWORD}&operatorcode=${operatorCode}&cricle=${circleCode}`;
    const data = await this._makeRequest(url);
    const isError = data.ERROR !== '0' && data.ERROR !== undefined && data.STATUS !== '0' && data.STATUS !== '1';
    return { success: !isError, data };
  }

  async detectDthOperator(mobile) {
    const url = `${PLANAPI_BASE_URL}/Mobile/DthOperatorFetch?apimember_id=${PLANAPI_MEMBER_ID}&api_password=${PLANAPI_PASSWORD}&dth_number=${mobile}`;
    const data = await this._makeRequest(url);
    const isError = !data.Operator && !data.operator && !data.DthName;
    return { success: !isError, data };
  }

  async fetchDthCustomerInfo(mobile, operatorCode) {
    const url = `${PLANAPI_BASE_URL}/Mobile/DTHBasicDetails?apimember_id=${PLANAPI_MEMBER_ID}&api_password=${PLANAPI_PASSWORD}&mobile_no=${mobile}&Opcode=${operatorCode}`;
    const data = await this._makeRequest(url);
    const isError = data.ERROR !== '0' && data.ERROR !== undefined && data.STATUS !== '0' && data.STATUS !== '1';
    return { success: !isError, data };
  }

  async fetchDthPlans(operatorCode) {
    const url = `${PLANAPI_BASE_URL}/Mobile/DthPlans?apimember_id=${PLANAPI_MEMBER_ID}&api_password=${PLANAPI_PASSWORD}&operatorcode=${operatorCode}`;
    const data = await this._makeRequest(url);
    const isError = data.ERROR !== '0' && data.ERROR !== undefined && data.STATUS !== '0' && data.STATUS !== '1';
    return { success: !isError, data };
  }

  async fetchElectricityBill(operatorCode, parameters) {
    const billNumber = parameters.bill_number || parameters.consumer_number || parameters.account_id || parameters.service_number || Object.values(parameters)[0] || '';
    const optional1 = parameters.optional1 || parameters.Optional1 || '';
    const optional2 = parameters.optional2 || parameters.Optional2 || '';
    const optional3 = parameters.optional3 || parameters.Optional3 || '';

    let url = `${PLANAPI_BASE_URL}/Mobile/ElectricityBillFetch?apimember_id=${PLANAPI_MEMBER_ID}&api_password=${PLANAPI_PASSWORD}&operator_code=${operatorCode}&bill_number=${encodeURIComponent(billNumber)}`;

    if (optional1 && optional1.trim() !== '') url += `&Optional1=${encodeURIComponent(optional1)}`;
    if (optional2 && optional2.trim() !== '') url += `&Optional2=${encodeURIComponent(optional2)}`;
    if (optional3 && optional3.trim() !== '') url += `&Optional3=${encodeURIComponent(optional3)}`;

    const data = await this._makeRequest(url);
    const isError = data.ERROR !== '0' && data.ERROR !== undefined && data.STATUS !== '0' && data.STATUS !== '1';
    return { success: !isError, data };
  }

  async fetchGasBill(operatorCode, parameters) {
    const billNumber = parameters.bill_number || parameters.consumer_number || parameters.account_id || Object.values(parameters)[0] || '';
    const url = `${PLANAPI_BASE_URL}/Mobile/GasInfoFetch?apimember_id=${PLANAPI_MEMBER_ID}&api_password=${PLANAPI_PASSWORD}&operator_code=${operatorCode}&ConsumerNo=${encodeURIComponent(billNumber)}`;

    const data = await this._makeRequest(url);
    const isError = data.ERROR !== '0' && data.ERROR !== undefined && data.STATUS !== '0' && data.STATUS !== '1';
    return { success: !isError, data };
  }

  async fetchFastagDetails(operatorCode, parameters) {
    const vehicleNumber = parameters.vehicleNumber || parameters.vehicle_number || Object.values(parameters)[0] || '';
    const url = `${PLANAPI_BASE_URL}/Mobile/FastagInfoFetch?apimember_id=${PLANAPI_MEMBER_ID}&api_password=${PLANAPI_PASSWORD}&operator_code=${operatorCode}&vehicle_number=${encodeURIComponent(vehicleNumber)}`;

    const data = await this._makeRequest(url);
    const isError = data.ERROR !== '0' && data.ERROR !== undefined && data.STATUS !== '0' && data.STATUS !== '1';
    return { success: !isError, data };
  }

  /**
   * Helper to verify if operator is supported for CheckLastRecharge and RechargeExpiryDate APIs.
   * PlanAPI documentation indicates support for Airtel (OpCode 2) & VI (OpCode 23) operators only.
   */
  isOperatorSupportedForLastRechargeAndExpiry(operatorCode) {
    if (!operatorCode) return false;
    const { resolvePlansApiOperatorCode } = require('../utils/operatorMapper');
    const plansApiOpCode = String(resolvePlansApiOperatorCode(operatorCode) || '').trim().toUpperCase();
    // Supported PlansAPI codes: 2 (or AT for Airtel) and 23 (or VI/ID for VI/Vodafone)
    return plansApiOpCode === '2' || plansApiOpCode === 'AT' || plansApiOpCode === '23' || plansApiOpCode === 'VI';
  }

  /**
   * Check Last Recharge via PlanAPI (/Mobile/CheckLastRecharge)
   * Strictly uses PlansAPI operator codes (2/AT for Airtel, 23/VI for VI).
   */
  async checkLastRecharge(mobileNumber, operatorCode) {
    const { resolvePlansApiOperatorCode } = require('../utils/operatorMapper');
    const plansApiOpCode = resolvePlansApiOperatorCode(operatorCode);

    if (!this.isOperatorSupportedForLastRechargeAndExpiry(operatorCode)) {
      return { supported: false, message: 'Last recharge information is not available for this operator.' };
    }

    const cleanMobile = String(mobileNumber).replace('+91', '').trim();
    const url = `${PLANAPI_BASE_URL}/Mobile/CheckLastRecharge?Apimember_Id=${PLANAPI_MEMBER_ID}&Api_Password=${PLANAPI_PASSWORD}&Operator_Code=${plansApiOpCode}&Mobile_No=${cleanMobile}`;

    try {
      const data = await this._makeRequest(url);

      const isError = (data.ERROR !== '0' && data.ERROR !== undefined) || data.STATUS === '0' || data.status === '0';
      return {
        supported: true,
        success: !isError,
        data: {
          mobileNo: data.MOBILENO || cleanMobile,
          amount: data.Amount || data.amount || null,
          rechargeDate: data.RechargeDate || data.rechargeDate || null,
          message: data.MESSAGE || data.message || 'Last recharge retrieved',
          raw: data,
        },
      };
    } catch (error) {
      logger.error('Plans', `CheckLastRecharge failed: ${error.message}`);
      return { supported: true, success: false, message: error.message };
    }
  }

  /**
   * Check Recharge Expiry via PlanAPI (/Mobile/RechargeExpiryDate)
   * Strictly uses PlansAPI operator codes (2/AT for Airtel, 23/VI for VI).
   */
  async checkRechargeExpiry(mobileNumber, operatorCode) {
    const { resolvePlansApiOperatorCode } = require('../utils/operatorMapper');
    const plansApiOpCode = resolvePlansApiOperatorCode(operatorCode);

    if (!this.isOperatorSupportedForLastRechargeAndExpiry(operatorCode)) {
      return { supported: false, message: 'Recharge expiry information is not available for this operator.' };
    }

    const cleanMobile = String(mobileNumber).replace('+91', '').trim();
    const url = `${PLANAPI_BASE_URL}/Mobile/RechargeExpiryDate?Apimember_Id=${PLANAPI_MEMBER_ID}&Api_Password=${PLANAPI_PASSWORD}&Operator_Code=${plansApiOpCode}&Mobile_No=${cleanMobile}`;

    try {
      const data = await this._makeRequest(url);

      const isError = (data.ERROR !== '0' && data.ERROR !== undefined) || data.STATUS === '0' || data.status === '0';
      return {
        supported: true,
        success: !isError,
        data: {
          mobileNo: data.MOBILENO || cleanMobile,
          outgoing: data.OUTGOING || data.outgoing || null,
          incoming: data.INCOMING || data.incoming || null,
          message: data.MESSAGE || data.message || 'Recharge expiry retrieved',
          raw: data,
        },
      };
    } catch (error) {
      logger.error('Plans', `RechargeExpiryDate failed: ${error.message}`);
      return { supported: true, success: false, message: error.message };
    }
  }
}

module.exports = new PlanApiService();
