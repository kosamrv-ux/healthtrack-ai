import { useState } from "react";
import { Link } from "react-router-dom";
import { useQuery } from "@tanstack/react-query";
import { patientsApi } from "@/api/client";
import type { Patient, PatientStatus } from "@/types";
import { Users, Search, ChevronRight, AlertCircle, RefreshCw } from "lucide-react";
import clsx from "clsx";

// ---------------------------------------------------------------------------
// Status badge component
// ---------------------------------------------------------------------------

function StatusBadge({ status }: { status: PatientStatus }) {
  const styles: Record<PatientStatus, { bg: string; text: string; label: string }> = {
    active: { bg: "#dcfce7", text: "#166534", label: "Active" },
    discharged: { bg: "#f3f4f6", text: "#374151", label: "Discharged" },
    deceased: { bg: "#fee2e2", text: "#991b1b", label: "Deceased" },
    inactive: { bg: "#fef9c3", text: "#854d0e", label: "Inactive" },
  };

  const s = styles[status];
  return (
    <span
      style={{
        display: "inline-block",
        padding: "2px 8px",
        borderRadius: "12px",
        fontSize: "11px",
        fontWeight: "600",
        backgroundColor: s.bg,
        color: s.text,
        textTransform: "uppercase",
        letterSpacing: "0.05em",
      }}
    >
      {s.label}
    </span>
  );
}

// ---------------------------------------------------------------------------
// Patient row
// ---------------------------------------------------------------------------

function PatientRow({ patient }: { patient: Patient }) {
  return (
    <Link
      to={`/patients/${patient.id}`}
      style={{
        display: "grid",
        gridTemplateColumns: "2fr 1fr 1fr 1fr 40px",
        alignItems: "center",
        padding: "14px 20px",
        borderBottom: "1px solid #f1f5f9",
        textDecoration: "none",
        color: "inherit",
        transition: "background-color 0.1s",
        gap: "12px",
      }}
      onMouseEnter={(e) =>
        ((e.currentTarget as HTMLElement).style.backgroundColor = "#f8fafc")
      }
      onMouseLeave={(e) =>
        ((e.currentTarget as HTMLElement).style.backgroundColor = "transparent")
      }
    >
      <div>
        <div style={{ fontSize: "14px", fontWeight: "500", color: "#111827" }}>
          {patient.first_name} {patient.last_name}
        </div>
        <div style={{ fontSize: "12px", color: "#6b7280", marginTop: "2px" }}>
          MRN: {patient.mrn}
        </div>
      </div>

      <div style={{ fontSize: "13px", color: "#374151" }}>
        {patient.ward ?? "—"}
      </div>

      <div style={{ fontSize: "13px", color: "#374151" }}>
        {patient.room_number ?? "—"}
      </div>

      <div>
        <StatusBadge status={patient.status} />
      </div>

      <ChevronRight size={16} color="#9ca3af" />
    </Link>
  );
}

// ---------------------------------------------------------------------------
// Main page
// ---------------------------------------------------------------------------

export function PatientListPage() {
  const [search, setSearch] = useState("");
  const [wardFilter, setWardFilter] = useState("");
  const [statusFilter, setStatusFilter] = useState<PatientStatus | "">("");
  const [page, setPage] = useState(1);

  const { data, isLoading, isError, refetch } = useQuery({
    queryKey: ["patients", { search, ward: wardFilter, status: statusFilter, page }],
    queryFn: () =>
      patientsApi.list({
        search: search || undefined,
        ward: wardFilter || undefined,
        status: statusFilter || undefined,
        page,
        per_page: 25,
      }),
    placeholderData: (prev) => prev,
  });

  return (
    <div style={{ padding: "32px" }}>
      {/* Page header */}
      <div
        style={{
          display: "flex",
          alignItems: "center",
          justifyContent: "space-between",
          marginBottom: "24px",
        }}
      >
        <div style={{ display: "flex", alignItems: "center", gap: "10px" }}>
          <Users size={24} color="#2563eb" />
          <div>
            <h1 style={{ fontSize: "20px", fontWeight: "700", color: "#111827" }}>
              Patients
            </h1>
            {data && (
              <p style={{ fontSize: "13px", color: "#6b7280", marginTop: "2px" }}>
                {data.meta.total} total
              </p>
            )}
          </div>
        </div>
      </div>

      {/* Filters */}
      <div
        style={{
          display: "flex",
          gap: "12px",
          marginBottom: "20px",
          flexWrap: "wrap",
        }}
      >
        {/* Search */}
        <div style={{ position: "relative", flex: "1", minWidth: "200px" }}>
          <Search
            size={15}
            style={{
              position: "absolute",
              left: "10px",
              top: "50%",
              transform: "translateY(-50%)",
              color: "#9ca3af",
            }}
          />
          <input
            type="text"
            placeholder="Search by MRN..."
            value={search}
            onChange={(e) => {
              setSearch(e.target.value);
              setPage(1);
            }}
            style={{
              width: "100%",
              padding: "8px 12px 8px 32px",
              border: "1px solid #e2e8f0",
              borderRadius: "6px",
              fontSize: "13px",
              outline: "none",
              boxSizing: "border-box",
            }}
          />
        </div>

        {/* Ward filter */}
        <select
          value={wardFilter}
          onChange={(e) => {
            setWardFilter(e.target.value);
            setPage(1);
          }}
          style={{
            padding: "8px 12px",
            border: "1px solid #e2e8f0",
            borderRadius: "6px",
            fontSize: "13px",
            color: wardFilter ? "#111827" : "#9ca3af",
            outline: "none",
            backgroundColor: "#fff",
          }}
        >
          <option value="">All wards</option>
          <option value="ICU">ICU</option>
          <option value="Cardiology">Cardiology</option>
          <option value="General">General</option>
          <option value="ER">ER</option>
        </select>

        {/* Status filter */}
        <select
          value={statusFilter}
          onChange={(e) => {
            setStatusFilter(e.target.value as PatientStatus | "");
            setPage(1);
          }}
          style={{
            padding: "8px 12px",
            border: "1px solid #e2e8f0",
            borderRadius: "6px",
            fontSize: "13px",
            color: statusFilter ? "#111827" : "#9ca3af",
            outline: "none",
            backgroundColor: "#fff",
          }}
        >
          <option value="">All statuses</option>
          <option value="active">Active</option>
          <option value="discharged">Discharged</option>
          <option value="inactive">Inactive</option>
        </select>

        <button
          onClick={() => refetch()}
          style={{
            padding: "8px 12px",
            border: "1px solid #e2e8f0",
            borderRadius: "6px",
            backgroundColor: "#fff",
            cursor: "pointer",
            display: "flex",
            alignItems: "center",
            gap: "6px",
            fontSize: "13px",
            color: "#374151",
          }}
        >
          <RefreshCw size={14} />
          Refresh
        </button>
      </div>

      {/* Table */}
      <div
        style={{
          backgroundColor: "#ffffff",
          borderRadius: "8px",
          border: "1px solid #e2e8f0",
          overflow: "hidden",
        }}
      >
        {/* Table header */}
        <div
          style={{
            display: "grid",
            gridTemplateColumns: "2fr 1fr 1fr 1fr 40px",
            padding: "10px 20px",
            borderBottom: "1px solid #e2e8f0",
            backgroundColor: "#f8fafc",
            gap: "12px",
          }}
        >
          {["Patient", "Ward", "Room", "Status", ""].map((h) => (
            <div
              key={h}
              style={{
                fontSize: "11px",
                fontWeight: "600",
                color: "#6b7280",
                textTransform: "uppercase",
                letterSpacing: "0.05em",
              }}
            >
              {h}
            </div>
          ))}
        </div>

        {/* Table body */}
        {isLoading && (
          <div style={{ padding: "40px", textAlign: "center", color: "#9ca3af" }}>
            Loading patients...
          </div>
        )}

        {isError && (
          <div
            style={{
              padding: "40px",
              textAlign: "center",
              color: "#ef4444",
              display: "flex",
              alignItems: "center",
              justifyContent: "center",
              gap: "8px",
            }}
          >
            <AlertCircle size={16} />
            Failed to load patients. Please try again.
          </div>
        )}

        {!isLoading && !isError && data?.data.length === 0 && (
          <div style={{ padding: "40px", textAlign: "center", color: "#9ca3af" }}>
            No patients found matching your filters.
          </div>
        )}

        {!isLoading &&
          !isError &&
          data?.data.map((patient) => (
            <PatientRow key={patient.id} patient={patient} />
          ))}
      </div>

      {/* Pagination */}
      {data && data.meta.total_pages > 1 && (
        <div
          style={{
            display: "flex",
            justifyContent: "space-between",
            alignItems: "center",
            marginTop: "16px",
          }}
        >
          <span style={{ fontSize: "13px", color: "#6b7280" }}>
            Page {data.meta.page} of {data.meta.total_pages} ({data.meta.total} patients)
          </span>
          <div style={{ display: "flex", gap: "8px" }}>
            <button
              onClick={() => setPage((p) => Math.max(1, p - 1))}
              disabled={page <= 1}
              style={{
                padding: "6px 12px",
                border: "1px solid #e2e8f0",
                borderRadius: "6px",
                fontSize: "13px",
                cursor: page <= 1 ? "not-allowed" : "pointer",
                opacity: page <= 1 ? 0.5 : 1,
                backgroundColor: "#fff",
              }}
            >
              Previous
            </button>
            <button
              onClick={() =>
                setPage((p) => Math.min(data.meta.total_pages, p + 1))
              }
              disabled={page >= data.meta.total_pages}
              style={{
                padding: "6px 12px",
                border: "1px solid #e2e8f0",
                borderRadius: "6px",
                fontSize: "13px",
                cursor: page >= data.meta.total_pages ? "not-allowed" : "pointer",
                opacity: page >= data.meta.total_pages ? 0.5 : 1,
                backgroundColor: "#fff",
              }}
            >
              Next
            </button>
          </div>
        </div>
      )}
    </div>
  );
}
